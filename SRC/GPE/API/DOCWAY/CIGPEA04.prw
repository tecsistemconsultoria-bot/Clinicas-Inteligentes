#include 'protheus.ch'
#include 'topconn.ch'
#include 'fileio.ch'

// Nome do arquivo de log desse processamento, usado por todas as chamadas de xLog
Static cArqLog := ""

/*/{Protheus.doc} u_CIGPEA04
Remove em lote elegiveis da API DocWay (contexto importdata, metodo DELETE).
Considera funcionarios que ja foram enviados como elegiveis (RA_XELDW = '1')
e com data prevista de exclusao (RA_XDTEXC) preenchida e menor ou igual
a data corrente (o "menor" cobre dias em que o job nao rodou).
Agrupados por filial: um lote (DELETE) e' enviado por filial, usando o
token daquela filial (envio feito pela funcao estatica xEnvDel).
Apos sucesso, grava RA_XELDW := '2' (removido da DocWay). Assim o funcionario
nao e' removido de novo nas proximas execucoes.
Alem do ConOut, cada mensagem e' gravada em \DOCWAY (Protheus_data do servidor, funcao xLog).
/*/
User Function CIGPEA04()
    Local cUrl         := "https://service.docway.com.br/stage-importdata/api/eligiblepatients"
    Local aItens       := {}
    Local aMatIt       := {}   // matriculas na mesma ordem de aItens, pra marcar depois
    Local oItem
    Local cToken       := ""
    Local cQuery       := ""
    Local cAliasTRB    := GetNextAlias()
    Local cDataNasc    := ""
    Local cCodFilAtual := ""

    cArqLog := "\DOCWAY\CIGPEA04_" + DTOS(Date()) + "_" + StrTran(Time(), ":", "") + ".TXT"

    RpcSetEnv("01", "01")

    cQuery := "SELECT RA_FILIAL AS FILIAL, RA_MAT AS MATRICULA, RA_CIC AS CPF, "
    cQuery += "RA_NOME AS NOME, RA_SEXO AS SEXO, RA_NASC AS NASCIMENTO, "
    cQuery += "RA_PLAPRE AS INSCRICAO "
    cQuery += "FROM " + RetSqlName("SRA") + " SRA "
    cQuery += "WHERE SRA.D_E_L_E_T_ = ' ' "
    cQuery += "AND RA_XDTEXC <> ' ' "
    cQuery += "AND RA_XDTEXC <= '" + DTOS(Date()) + "' "
    cQuery += "AND RA_XELDW = '1' "
    cQuery += "ORDER BY RA_FILIAL, RA_MAT "

    cQuery := ChangeQuery(cQuery)
    DbUseArea(.T., "TOPCONN", TcGenQry(,,cQuery), cAliasTRB, .F., .T.)

    xLog("===== Inicio do processamento CIGPEA04 (remocao de elegiveis) =====")

    If (cAliasTRB)->(Eof())
        xLog("DocWay API (Remocao): Nenhum funcionario para remover hoje.")
        (cAliasTRB)->(DbCloseArea())
        RpcClearEnv()
        Return .T.
    EndIf

    While (cAliasTRB)->(!EOF())

        xLog("Registro lido -> Filial: " + (cAliasTRB)->FILIAL + " / Matricula: " + (cAliasTRB)->MATRICULA)

        // Ao mudar de filial: envia o lote pendente da anterior e autentica de novo
        If (cAliasTRB)->FILIAL <> cCodFilAtual

            xEnvDel(cCodFilAtual, aItens, aMatIt, cToken, cUrl)
            aItens := {}
            aMatIt := {}

            cCodFilAtual := (cAliasTRB)->FILIAL
            cToken       := u_CIGPEA01(cCodFilAtual)

            If Empty(cToken)
                xLog("DocWay API (Remocao): Token nao obtido para a filial " + cCodFilAtual + ". Funcionarios dessa filial serao ignorados.")
            Else
                xLog("TOKEN TEMPORARIO (remover depois): [" + cToken + "] Tamanho: " + cValToChar(Len(cToken)))
            EndIf
        EndIf

        // Sem token valido pra essa filial, pula o funcionario e segue pro proximo
        If Empty(cToken)
            (cAliasTRB)->(DbSkip())
            Loop
        EndIf

        If !Empty((cAliasTRB)->NASCIMENTO)
            cDataNasc := SubStr((cAliasTRB)->NASCIMENTO, 1, 4) + "-" + ;
                         SubStr((cAliasTRB)->NASCIMENTO, 5, 2) + "-" + ;
                         SubStr((cAliasTRB)->NASCIMENTO, 7, 2)
        Else
            cDataNasc := ""
        EndIf

        // Mesmos dados enviados no POST do CIGPEA03, apenas os campos que o DELETE pede
        oItem := JsonObject():New()
        oItem['name']           := AllTrim((cAliasTRB)->NOME)
        oItem['cardNumber']     := AllTrim((cAliasTRB)->INSCRICAO)
        oItem['documentNumber'] := AllTrim((cAliasTRB)->CPF)
        oItem['dateOfBirth']    := cDataNasc
        oItem['gender']         := AllTrim((cAliasTRB)->SEXO)
        oItem['category']       := "docway"
        oItem['subCategory']    := "docway"

        aAdd(aItens, oItem)
        aAdd(aMatIt, AllTrim((cAliasTRB)->MATRICULA))

        xLog("Matricula " + (cAliasTRB)->MATRICULA + " adicionada ao lote de remocao da filial " + cCodFilAtual + ".")

        (cAliasTRB)->(DbSkip())
    EndDo

    (cAliasTRB)->(DbCloseArea())

    xEnvDel(cCodFilAtual, aItens, aMatIt, cToken, cUrl) // ultimo lote pendente

    xLog("DocWay API (Remocao): Processo de remocao finalizado.")
    xLog("===== Fim do processamento CIGPEA04 =====")

    RpcClearEnv()

Return .T.

/*/{Protheus.doc} xEnvDel
Envia um lote (DELETE) de elegiveis de UMA filial para a API DocWay.
Sucesso = codigo HTTP na faixa 200 a 299 E retorno com "errors" igual a 0
(a API devolve o mesmo formato do POST: success / errors / eligiblePatientsErrors).
Em caso de sucesso, marca RA_XELDW := "2".
@param cCodFil  Caracter - Filial dona do lote (usada pra montar a chave SRA)
@param aItens   Array    - Itens (JsonObject) montados pro payload
@param aMatIt   Array    - Matriculas na mesma ordem de aItens
@param cToken   Caracter - Token Bearer ja obtido pra essa filial
@param cUrl     Caracter - URL do endpoint eligiblepatients
/*/
Static Function xEnvDel(cCodFil, aItens, aMatIt, cToken, cUrl)
    Local aHeader   := {}
    Local cJsonStr  := ""
    Local cResponse := ""
    Local cHeadRet  := ""
    Local nStatus   := 0
    Local nI        := 0
    Local oJsonRet
    Local lSucesso  := .F.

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

    xLog("DocWay API (Remocao): Enviando lote da filial " + cCodFil + " com " + cValToChar(Len(aItens)) + " funcionario(s).")
    xLog("Payload enviado: " + cJsonStr)

    // HttpPost so faz POST; pra DELETE usamos HttpQuote informando o metodo
    cResponse := HttpQuote(cUrl, "DELETE", "", cJsonStr, 120, aHeader, @cHeadRet)
    nStatus   := HTTPGetStatus()

    xLog("Status HTTP retornado: " + cValToChar(nStatus))
    xLog("Resposta bruta da API: " + IIf(ValType(cResponse) == "C", cResponse, ""))

    If ValType(cResponse) <> "C"
        cResponse := ""
    EndIf

    // HTTP ok: confere o "errors" do retorno antes de considerar sucesso
    If nStatus >= 200 .And. nStatus <= 299

        If '"title":' $ cResponse .Or. '"errors":{' $ cResponse
            // Erro de validacao (mesmo formato tratado no CIGPEA03) - nao decodifica
            xLog("DocWay API (Remocao): Lote da filial " + cCodFil + " rejeitado (erro de validacao). Resposta: " + cResponse)
        ElseIf !Empty(cResponse)
            oJsonRet := Nil
            BEGIN SEQUENCE
                FWJsonDeserialize(cResponse, @oJsonRet)
            RECOVER USING oErrJson
                xLog("DocWay API (Remocao): Falha ao interpretar JSON de retorno na filial " + cCodFil + ". Resposta bruta: " + cResponse)
                oJsonRet := Nil
            END SEQUENCE

            If ValType(oJsonRet) == "O"
                If ValType(oJsonRet:errors) == "N" .And. oJsonRet:errors == 0
                    lSucesso := .T.
                    xLog("DocWay API (Remocao): Filial " + cCodFil + " - Sucesso=" + cValToChar(oJsonRet:success) + " Erros=0")
                Else
                    xLog("DocWay API (Remocao): Lote da filial " + cCodFil + " com erros, ninguem foi marcado como removido. Resposta: " + cResponse)
                EndIf
                FreeObj(oJsonRet)
            EndIf
        Else
            // Sem corpo (como diz a documentacao): considera o HTTP ok como sucesso
            lSucesso := .T.
        EndIf

    ElseIf nStatus == 0
        xLog("DocWay API (Remocao): Falha na requisicao da filial " + cCodFil + ". Timeout ou servidor indisponivel.")
    Else
        xLog("DocWay API (Remocao): Lote da filial " + cCodFil + " rejeitado (HTTP " + cValToChar(nStatus) + "). Ninguem foi marcado como removido. Resposta: " + cResponse)
    EndIf

    If lSucesso

        xLog("DocWay API (Remocao): Lote da filial " + cCodFil + " removido com sucesso.")

        SRA->(DbSetOrder(1)) // Filial + Matricula
        For nI := 1 To Len(aMatIt)
            If SRA->(DbSeek(cCodFil + aMatIt[nI]))
                RecLock("SRA", .F.)
                SRA->RA_XELDW := "2"
                SRA->(MsUnlock())
                xLog("RA_XELDW marcado como '2' (removido) para a matricula " + aMatIt[nI] + " (filial " + cCodFil + ").")
            Else
                xLog("ATENCAO: nao encontrou o registro da matricula " + aMatIt[nI] + " (filial " + cCodFil + ") na SRA pra marcar o RA_XELDW.")
            EndIf
        Next nI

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
