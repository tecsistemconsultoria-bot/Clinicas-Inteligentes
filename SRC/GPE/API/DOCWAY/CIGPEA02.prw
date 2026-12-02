#include 'protheus.ch'
#include 'topconn.ch'

/*/{Protheus.doc} u_CIGPEA02
Envia os dados do paciente para a API DocWay em lote (via job).
Considera funcionários com integração habilitada (RA_XINTEG = '1') e
data de integração (RA_XDTINT) igual à data corrente. Agrupados por
filial: a autenticação (u_CIGPEA01) é feita uma vez a cada troca de
filial, reaproveitando o token para todos os funcionários dela.
/*/
User Function CIGPEA02()
    Local cUrl        := "https://service.docway.com.br/stage-client/api/patients"
    Local cResponse   := ""
    Local cHeadRet    := ""
    Local aHeader     := {}
    Local oPayload
    Local cJsonStr    := ""
    Local cToken      := ""
    Local oJsonRetorno
    Local cIdDocWay   := ""
    Local cQuery      := ""
    Local cAliasTRB   := GetNextAlias()
    Local cDataNasc   := ""
    Local cSexoStr    := ""
    Local cFilAtual   := ""

    RpcSetEnv("01","01")

    // Ordenada por filial para facilitar o agrupamento no loop abaixo
    cQuery := "SELECT RA_FILIAL AS FILIAL, RA_MAT AS MATRICULA, RA_CIC AS CPF, "
    cQuery += "RA_NOME AS NOME, RA_SEXO AS SEXO, RA_PLAPRE AS INSCRICAO, "
    cQuery += "RA_NASC AS NASCIMENTO, RA_EMAIL AS EMAIL "
    cQuery += "FROM " + RetSqlName("SRA") + " SRA "
    cQuery += "WHERE SRA.D_E_L_E_T_ = ' ' AND RTRIM(RA_XDOCID) = '' "
    cQuery += "AND RA_XINTEG = '1' "
    cQuery += "AND RA_XDTINT = '" + DTOS(Date()) + "' "
    cQuery += "ORDER BY RA_FILIAL, RA_MAT "

    cQuery := ChangeQuery(cQuery)
    DbUseArea(.T., "TOPCONN", TcGenQry(,,cQuery), cAliasTRB, .F., .T.)

    While (cAliasTRB)->(!EOF())

        // Sempre que o registro muda de filial, autentica de novo (uma vez por filial)
        If (cAliasTRB)->FILIAL <> cFilAtual

            cFilAtual := (cAliasTRB)->FILIAL
            cToken       := u_CIGPEA01(cFilAtual)

            If Empty(cToken)
                ConOut("DocWay API: Token nao obtido para a filial " + cFilAtual + ". Funcionarios dessa filial serao ignorados.")
            Else
                aHeader := {}
                aAdd(aHeader, "Content-Type: application/json")
                aAdd(aHeader, "Authorization: Bearer " + cToken)
            EndIf

        EndIf

        // Sem token valido pra essa filial, pula o funcionario e segue pro proximo
        If Empty(cToken)
            (cAliasTRB)->(DbSkip())
            Loop
        EndIf

        oPayload := JsonObject():New()

        If !Empty((cAliasTRB)->NASCIMENTO)
            cDataNasc := SubStr((cAliasTRB)->NASCIMENTO, 1, 4) + "-" + ;
                         SubStr((cAliasTRB)->NASCIMENTO, 5, 2) + "-" + ;
                         SubStr((cAliasTRB)->NASCIMENTO, 7, 2)
        Else
            cDataNasc := ""
        EndIf

        If (cAliasTRB)->SEXO == "M"
            cSexoStr := "masculino"
        ElseIf (cAliasTRB)->SEXO == "F"
            cSexoStr := "feminino"
        Else
            cSexoStr := "indefinido"
        EndIf

        oPayload['Name']                  := AllTrim((cAliasTRB)->NOME)
        oPayload['HealthInsuranceNumber'] := AllTrim((cAliasTRB)->INSCRICAO)
        oPayload['DateOfBirth']           := cDataNasc
        oPayload['Sexo']                  := cSexoStr
        oPayload['Cpf']                   := AllTrim((cAliasTRB)->CPF)
        oPayload['email']                 := AllTrim((cAliasTRB)->EMAIL)
        
        cJsonStr := oPayload:ToJson()

        ConOut("DocWay API: Enviando dados da matricula " + (cAliasTRB)->MATRICULA + " (filial " + cFilAtual + ")")
        cResponse := HttpPost(cUrl, "application/json", cJsonStr, 120, aHeader, @cHeadRet)
        
        If !Empty(cResponse)

            oJsonRetorno := Nil

            BEGIN SEQUENCE
                FWJsonDeserialize(cResponse, @oJsonRetorno)
            RECOVER USING oErrJson
                ConOut("DocWay API: Falha ao interpretar JSON de retorno na matricula " + (cAliasTRB)->MATRICULA + ". Resposta bruta: " + cResponse)
                oJsonRetorno := Nil
            END SEQUENCE

            If ValType(oJsonRetorno) == "O"
                
                cIdDocWay := oJsonRetorno:id
                
                ConOut("DocWay API: Sucesso! Matricula: " + (cAliasTRB)->MATRICULA + " -> ID DocWay: " + cIdDocWay)
                
                SRA->(DbSetOrder(1)) // Filial + Matricula
                If SRA->(DbSeek((cAliasTRB)->FILIAL + (cAliasTRB)->MATRICULA))
                    RecLock("SRA", .F.)
                    SRA->RA_XDOCID := cIdDocWay
                    SRA->(MsUnlock())
                EndIf
            Else
                ConOut("DocWay API: Erro de integracao na matricula " + (cAliasTRB)->MATRICULA + ". Retorno: " + cResponse)
            EndIf
            
            If ValType(oJsonRetorno) == "O"
                FreeObj(oJsonRetorno)
            EndIf

        Else
            ConOut("DocWay API: Falha na requisição. Timeout ou servidor indisponivel para a matricula " + (cAliasTRB)->MATRICULA)
        EndIf
        
        FreeObj(oPayload)
        cResponse := "" 
        
        (cAliasTRB)->(DbSkip())

    EndDo

    (cAliasTRB)->(DbCloseArea())

    ConOut("DocWay API: Processo de envio finalizado.")

    RpcClearEnv()

Return .T.
