#include 'protheus.ch'
#include 'topconn.ch'
#include 'fileio.ch'

// Nome do arquivo de log desse processamento, usado por todas as chamadas de xLog
Static cArqLog := ""

/*/{Protheus.doc} u_CIGPEA03
Envia em lote a base de elegíveis para a API DocWay (contexto importdata).
Considera funcionários com integração habilitada (RA_XINTEG = '1'),
data de integração (RA_XDTINT) igual à data corrente, e que ainda não
tenham sido enviados como elegíveis (RA_XELDW <> '1').
Agrupados por filial: um lote (POST) é enviado por filial, usando o
token daquela filial (envio feito pela funcao estatica xEnvPost).
Alem do ConOut, cada mensagem e' gravada em \DOCWAY (Protheus_data do servidor, funcao xLog),
pra conferir a execucao mesmo sem acesso ao console do AppServer.
/*/
User Function CIGPEA03()
    Local cUrl        := "https://service.docway.com.br/stage-importdata/api/eligiblepatients"
    Local aItens      := {}
    Local aMatIt      := {}   // matriculas na mesma ordem de aItens, pra marcar depois
    Local oItem
    Local cToken      := ""
    Local cQuery      := ""
    Local cAliasTRB   := GetNextAlias()
    Local cDataNasc   := ""
    Local cCpf        := ""
    Local cCodFilAtual := ""

    cArqLog := "\DOCWAY\CIGPEA03_" + DTOS(Date()) + "_" + StrTran(Time(), ":", "") + ".TXT"

    RpcSetEnv("01", "01")

    cQuery := "SELECT RA_FILIAL AS FILIAL, RA_MAT AS MATRICULA, RA_CIC AS CPF, "
    cQuery += "RA_NOME AS NOME, RA_SEXO AS SEXO, RA_NASC AS NASCIMENTO, "
    cQuery += "RA_EMAIL AS EMAIL, RA_TELEFON AS TELEFONE, RA_PLAPRE AS INSCRICAO "
    cQuery += "FROM " + RetSqlName("SRA") + " SRA "
    cQuery += "WHERE SRA.D_E_L_E_T_ = ' ' "
    cQuery += "AND RA_XINTEG = '1' "
    cQuery += "AND RA_XDTINT = '" + DTOS(Date()) + "' "
    cQuery += "AND RA_XELDW <> '1' "
    cQuery += "ORDER BY RA_FILIAL, RA_MAT "

    cQuery := ChangeQuery(cQuery)
    DbUseArea(.T., "TOPCONN", TcGenQry(,,cQuery), cAliasTRB, .F., .T.)

    xLog("===== Inicio do processamento CIGPEA03 =====")

    If (cAliasTRB)->(Eof())
        xLog("DocWay API (Elegiveis): Nenhum funcionario para integrar hoje.")
        (cAliasTRB)->(DbCloseArea())
        RpcClearEnv()
        Return .T.
    EndIf

    While (cAliasTRB)->(!EOF())

        xLog("Registro lido -> Filial: " + (cAliasTRB)->FILIAL + " / Matricula: " + (cAliasTRB)->MATRICULA)

        // Ao mudar de filial: fecha e envia o lote pendente da anterior e autentica de novo
        If (cAliasTRB)->FILIAL <> cCodFilAtual

            xEnvPost(cCodFilAtual, aItens, aMatIt, cToken, cUrl)
            aItens := {}
            aMatIt := {}

            cCodFilAtual := (cAliasTRB)->FILIAL
            cToken       := u_CIGPEA01(cCodFilAtual)

            If Empty(cToken)
                xLog("DocWay API (Elegiveis): Token nao obtido para a filial " + cCodFilAtual + ". Funcionarios dessa filial serao ignorados.")
            Else
                xLog("DocWay API (Elegiveis): Token obtido com sucesso para a filial " + cCodFilAtual + ".")
            EndIf

        EndIf

        // Sem token valido pra essa filial, pula o funcionario e segue pro proximo
        If Empty(cToken)
            (cAliasTRB)->(DbSkip())
            Loop
        EndIf

        cCpf := AllTrim((cAliasTRB)->CPF)

        If !Empty((cAliasTRB)->NASCIMENTO)
            cDataNasc := SubStr((cAliasTRB)->NASCIMENTO, 1, 4) + "-" + ;
                         SubStr((cAliasTRB)->NASCIMENTO, 5, 2) + "-" + ;
                         SubStr((cAliasTRB)->NASCIMENTO, 7, 2)
        Else
            cDataNasc := ""
        EndIf

        oItem := JsonObject():New()
        oItem['name']                 := AllTrim((cAliasTRB)->NOME)
        oItem['cardNumber']           := AllTrim((cAliasTRB)->INSCRICAO)  // provisorio (testes): RA_PLAPRE, mesmo campo usado como HealthInsuranceNumber em CIGPEA02
        oItem['documentNumber']       := cCpf
        oItem['dateOfBirth']          := cDataNasc
        oItem['gender']               := AllTrim((cAliasTRB)->SEXO)
        oItem['category']             := "docway"
        oItem['subCategory']          := "docway"
        oItem['holderDocumentNumber'] := cCpf
        oItem['phoneNumber']          := AllTrim((cAliasTRB)->TELEFONE)
        oItem['email']                := AllTrim((cAliasTRB)->EMAIL)
        oItem['DocumentIsCPF']        := (Len(cCpf) == 11)

        aAdd(aItens, oItem)
        aAdd(aMatIt, AllTrim((cAliasTRB)->MATRICULA))

        xLog("Matricula " + (cAliasTRB)->MATRICULA + " adicionada ao lote da filial " + cCodFilAtual + ".")

        (cAliasTRB)->(DbSkip())
    EndDo

    (cAliasTRB)->(DbCloseArea())

    xEnvPost(cCodFilAtual, aItens, aMatIt, cToken, cUrl) // ultimo lote pendente

    xLog("DocWay API (Elegiveis): Processo de envio finalizado.")
    xLog("===== Fim do processamento CIGPEA03 =====")

    RpcClearEnv()

Return .T.

/*/{Protheus.doc} xEnvPost
Envia um lote (POST) de elegíveis de UMA filial para a API DocWay,
trata o retorno e marca RA_XELDW := "1" nos funcionarios enviados com sucesso.
Funcao estatica auxiliar do CIGPEA03, chamada uma vez a cada troca de filial.
@param cCodFil  Caracter - Filial dona do lote (usada pra montar a chave SRA)
@param aItens   Array    - Itens (JsonObject) montados pro payload
@param aMatIt   Array    - Matriculas na mesma ordem de aItens
@param cToken   Caracter - Token Bearer ja obtido pra essa filial
@param cUrl     Caracter - URL do endpoint eligiblepatients
/*/
Static Function xEnvPost(cCodFil, aItens, aMatIt, cToken, cUrl)
    Local aHeader    := {}
    Local cJsonStr   := ""
    Local cResponse  := ""
    Local cHeadRet   := ""
    Local oJsonRet
    Local nI         := 0
    Local lErroValidacao := .F.

    If Len(aItens) == 0
        Return .T.
    EndIf

    aAdd(aHeader, "Content-Type: application/json")
    aAdd(aHeader, "Authorization: bearer " + cToken)

    cJsonStr := "["
    For nI := 1 To Len(aItens)
        cJsonStr += aItens[nI]:ToJson()
        If nI < Len(aItens)
            cJsonStr += ","
        EndIf
    Next nI
    cJsonStr += "]"

    xLog("DocWay API (Elegiveis): Enviando lote da filial " + cCodFil + " com " + cValToChar(Len(aItens)) + " funcionario(s).")
    xLog("Payload enviado: " + cJsonStr)

    cResponse := HttpPost(cUrl, "", cJsonStr, 120, aHeader, @cHeadRet)

    xLog("Resposta bruta da API: " + cResponse)

    If !Empty(cResponse)

        // Erro de validacao: a API devolve as chaves de "errors" no formato "[0].CardNumber",
        // que quebra o FWJsonDeserialize. Detecta esse formato ANTES de tentar decodificar.
        If '"title":' $ cResponse .Or. '"errors":{' $ cResponse

            xLog("DocWay API (Elegiveis): Lote da filial " + cCodFil + " rejeitado pela API (erro de validacao). Ninguem foi marcado como enviado. Resposta: " + cResponse)
            lErroValidacao := .T.
            oJsonRet := Nil

        Else

            oJsonRet := Nil
            BEGIN SEQUENCE
                FWJsonDeserialize(cResponse, @oJsonRet)
            RECOVER USING oErrJson
                xLog("DocWay API (Elegiveis): Falha ao interpretar JSON de retorno na filial " + cCodFil + ". Resposta bruta: " + cResponse)
                oJsonRet := Nil
            END SEQUENCE

        EndIf

        If ValType(oJsonRet) == "O"

            // "errors" vem como contador (N) em sucesso, ou como objeto/array de erros
            // de validacao quando a API rejeita o lote - checa o tipo antes de comparar
            If ValType(oJsonRet:errors) == "N" .And. oJsonRet:errors == 0
                xLog("DocWay API (Elegiveis): Filial " + cCodFil + " - Sucesso=" + cValToChar(oJsonRet:success) + " Erros=0")

                SRA->(DbSetOrder(1)) // Filial + Matricula
                For nI := 1 To Len(aMatIt)
                    If SRA->(DbSeek(cCodFil + aMatIt[nI]))
                        RecLock("SRA", .F.)
                        SRA->RA_XELDW := "1"
                        SRA->(MsUnlock())
                        xLog("RA_XELDW marcado como '1' para a matricula " + aMatIt[nI] + " (filial " + cCodFil + ").")
                    Else
                        xLog("ATENCAO: nao encontrou o registro da matricula " + aMatIt[nI] + " (filial " + cCodFil + ") na SRA pra marcar o RA_XELDW.")
                    EndIf
                Next nI
            Else
                xLog("DocWay API (Elegiveis): Lote da filial " + cCodFil + " com erros, ninguem foi marcado como enviado. Resposta: " + cResponse)
            EndIf

        ElseIf !lErroValidacao
            xLog("DocWay API (Elegiveis): Retorno inesperado na filial " + cCodFil + ": " + cResponse)
        EndIf

        If ValType(oJsonRet) == "O"
            FreeObj(oJsonRet)
        EndIf
    Else
        xLog("DocWay API (Elegiveis): Falha na requisicao da filial " + cCodFil + ". Timeout ou servidor indisponivel.")
    EndIf

Return .T.

/*/{Protheus.doc} xLog
Grava uma mensagem no ConOut e, em anexo, no arquivo definido em cArqLog.
Cria a pasta \DOCWAY (na raiz do Protheus_data do servidor) se ela ainda nao existir.
@param cMsg Caracter - Mensagem a ser gravada
/*/
Static Function xLog(cMsg)
    Local nHandle := 0
    Local cLinha  := Time() + " - " + cMsg + CRLF

    ConOut(cMsg)

    If Empty(cArqLog)
        Return Nil
    EndIf

    If !ExistDir("\DOCWAY")
        MakeDir("\DOCWAY")
    EndIf

    If File(cArqLog)
        nHandle := FOpen(cArqLog, FO_READWRITE)
        FSeek(nHandle, 0, FS_END)
    Else
        nHandle := FCreate(cArqLog)
    EndIf

    If nHandle > 0
        FWrite(nHandle, cLinha)
        FClose(nHandle)
    EndIf

Return Nil
