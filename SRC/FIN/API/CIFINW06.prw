#include "totvs.ch"
#include "restful.ch"

/*/{Protheus.doc} CIFINW06
Endpoint REST que recebe o extrato diario FitBank enviado pelo Ecuro
e grava na tabela intermediaria ZE3 (cabecalho) / ZE4 (lancamentos).

URL.......: https://escritorio135422.protheus.cloudtotvs.com.br:4050/rest/EXTRATOBANCARIO
Metodo....: POST
Credencial: a mesma do RECEBEPV (Basic Auth do REST)
Cabecalhos: Content-Type: application/json / TenantId: 01,000101

Uma requisicao = uma clinica em um dia (numctrl = <clinicId>-AAAA-MM-DD).
A contabilizacao/conciliacao fica para a segunda etapa (processar os dados), lendo ZE3/ZE4 com status 1.

Respostas (contrato da secao 2 da especificacao Ecuro):
 201 {"Codigo":"201","Mensagem":"Pedido com sucesso, numero de controle: <numctrl>"}
 400 {"errorCode":400,"errorMessage":"Json ja enviado com este numero de controle: <numctrl>"}
 400 {"errorCode":400,"errorMessage":"<motivo da recusa>"}
 500 {"errorCode":500,"errorMessage":"<erro de gravacao>"}

Parametro MV_XEXTUPS (L, opcional, padrao .F.):
 .F. = numctrl repetido devolve "Json ja enviado"
 .T. = numctrl repetido substitui o extrato (upsert), se ainda nao processado

@type  User Function
@since 16/12/2026
/*/
User Function CIFINW06()
Return

WSRESTFUL EXTRATOBANCARIO DESCRIPTION "Recebe extrato bancario FitBank do Ecuro"
    WSMETHOD POST DESCRIPTION "Recebe o extrato de uma clinica em um dia" WSSYNTAX "/EXTRATOBANCARIO"
END WSRESTFUL

WSMETHOD POST WSSERVICE EXTRATOBANCARIO
    Local cBody    := ::GetContent()
    Local cAux     := ""
    Local oJson    := JsonObject():New()
    Local cErro    := ""
    Local cNumCtrl := ""
    Local aRet     := {}

    ::SetContentType("application/json")

    ConOut("[EXTRATOBANCARIO] Recebido em " + DToC(Date()) + " " + Time() + " - " + cValToChar(Len(cBody)) + " bytes")

    // Corpo chega em UTF-8; converte para o padrao do Protheus
    cAux := DecodeUTF8(cBody)
    If ValType(cAux) == "C"
        cBody := cAux
    EndIf

    cErro := oJson:FromJson(cBody)
    If ValType(cErro) == "C"
        ConOut("[EXTRATOBANCARIO] JSON invalido: " + cErro)
        RespErro(Self, 400, "JSON invalido: " + cErro)
        FreeObj(oJson)
        Return .T.
    EndIf

    // Validacoes de negocio (recusa = 400 com errorMessage, nunca 404/405)
    cNumCtrl := AllTrim(JsVal(oJson, "numctrl"))
    cErro    := ValidaExt(oJson, cNumCtrl)
    If !Empty(cErro)
        ConOut("[EXTRATOBANCARIO] Recusado " + cNumCtrl + ": " + cErro)
        RespErro(Self, 400, cErro)
        FreeObj(oJson)
        Return .T.
    EndIf

    // Grava ZE3/ZE4. aRet = {nCodHttp, cMensagem}
    aRet := GrvExtrato(oJson, cNumCtrl)

    If aRet[1] >= 400
        ConOut("[EXTRATOBANCARIO] " + cNumCtrl + " -> " + cValToChar(aRet[1]) + " " + aRet[2])
        RespErro(Self, aRet[1], aRet[2])
    Else
        ConOut("[EXTRATOBANCARIO] " + cNumCtrl + " -> gravado")
        RespOk(Self, cNumCtrl)
    EndIf

    FreeObj(oJson)
Return .T.

/***********************************************************************
Autor: Otavio Barreiro
Data: 16/12/2026
Tipo: Integracao
Rotina: Financeiro
Funcao: ValidaExt
Info: Valida os campos obrigatorios do extrato. Retorna o motivo da recusa ou vazio
************************************************************************/
Static Function ValidaExt(oJson, cNumCtrl)
    Local cErro   := ""
    Local cData   := AllTrim(JsVal(oJson, "date"))
    Local aEntr   := oJson["entries"]
    Local nI      := 0

    Do Case
        Case Empty(cNumCtrl)
            cErro := "Campo obrigatorio nao informado: numctrl"
        Case Len(cNumCtrl) > TamSX3("ZE3_NUMCTR")[1]
            cErro := "Campo numctrl maior que o permitido (" + cValToChar(TamSX3("ZE3_NUMCTR")[1]) + ")"
        Case Empty(SoAlfaNum(JsVal(oJson, "cnpj_clinica")))
            cErro := "Campo obrigatorio nao informado: cnpj_clinica"
        Case Empty(cData)
            cErro := "Campo obrigatorio nao informado: date"
        Case Empty(DataIso(cData))
            cErro := "Campo date invalido (esperado AAAA-MM-DD): " + cData
        Case ValType(aEntr) <> "A"
            cErro := "Campo obrigatorio nao informado: entries"
    EndCase

    // Cada lancamento precisa de data e valor
    If Empty(cErro)
        For nI := 1 To Len(aEntr)
            If ValType(aEntr[nI]) <> "J"
                cErro := "entries[" + cValToChar(nI) + "] nao e um objeto"
            ElseIf Empty(DataIso(JsVal(aEntr[nI], "entryDate")))
                cErro := "entries[" + cValToChar(nI) + "].entryDate invalido"
            ElseIf !(ValType(aEntr[nI]["value"]) $ "N|C")
                cErro := "entries[" + cValToChar(nI) + "].value nao informado"
            EndIf
            If !Empty(cErro)
                Exit
            EndIf
        Next nI
    EndIf
Return cErro

/***********************************************************************
Autor: Otavio Barreiro
Data: 16/12/2026
Tipo: Integracao
Rotina: Financeiro
Funcao: GrvExtrato
Info: Grava o extrato nas tabelas ZE3 (cabecalho) e ZE4 (lancamentos)
************************************************************************/
Static Function GrvExtrato(oJson, cNumCtrl)
    Local aArea    := GetArea()
    Local aRet     := {201, "Extrato gravado com sucesso"}
    Local lUpsert  := SuperGetMV("MV_XEXTUPS", .F., .F.)
    Local cChave   := PadR(cNumCtrl, TamSX3("ZE3_NUMCTR")[1])
    Local aEntr    := oJson["entries"]
    Local lInclui  := .T.
    Local lSaldoOk := ValType(oJson["openingBalance"]) $ "N|C" .And. ValType(oJson["closingBalance"]) $ "N|C"
    Local nTotCre  := 0
    Local nTotDeb  := 0
    Local nValor   := 0
    Local oItem    := Nil
    Local nI       := 0
    Local bErroAnt := Nil
    Local cErroExe := ""
    Local cDtLanc  := ""

    DbSelectArea("ZE3")
    ZE3->(DbSetOrder(1)) // ZE3_FILIAL+ZE3_NUMCTR
    If ZE3->(DbSeek(xFilial("ZE3") + cChave))
        If !lUpsert
            RestArea(aArea)
            Return {400, "Json ja enviado com este numero de controle: " + cNumCtrl}
        EndIf
        // Upsert: so substitui enquanto o extrato nao foi processado
        If ZE3->ZE3_STATUS <> "1"
            RestArea(aArea)
            Return {400, "Extrato ja processado no Protheus, correcao nao permitida: " + cNumCtrl}
        EndIf
        lInclui := .F.
    EndIf

    // Totais de credito (+) e debito (-) para conferencia
    For nI := 1 To Len(aEntr)
        nValor := JsVal(aEntr[nI], "value", "N")
        If nValor >= 0
            nTotCre += nValor
        Else
            nTotDeb += Abs(nValor)
        EndIf
    Next nI

    bErroAnt := ErrorBlock({|oErr| cErroExe := oErr:Description, Break(oErr)})

    Begin Sequence
        Begin Transaction

            // Upsert: remove os lancamentos anteriores do mesmo numctrl
            If !lInclui
                DbSelectArea("ZE4")
                ZE4->(DbSetOrder(1)) // ZE4_FILIAL+ZE4_NUMCTR+ZE4_ITEM
                ZE4->(DbSeek(xFilial("ZE4") + cChave))
                While ZE4->(!Eof()) .And. ZE4->(ZE4_FILIAL + ZE4_NUMCTR) == xFilial("ZE4") + cChave
                    RecLock("ZE4", .F.)
                        ZE4->(DbDelete())
                    ZE4->(MsUnlock())
                    ZE4->(DbSkip())
                EndDo
            EndIf

            RecLock("ZE3", lInclui)
                If lInclui
                    ZE3->ZE3_FILIAL := xFilial("ZE3")
                    ZE3->ZE3_NUMCTR := cChave
                    ZE3->ZE3_DTINC  := Date()
                    ZE3->ZE3_HRINC  := Time()
                Else
                    ZE3->ZE3_DTALT  := Date()
                    ZE3->ZE3_HRALT  := Time()
                EndIf
                ZE3->ZE3_IDCLIN := IdClinica(cNumCtrl)
                ZE3->ZE3_TIPO   := JsVal(oJson, "type")
                ZE3->ZE3_CNPJ   := SoAlfaNum(JsVal(oJson, "cnpj_clinica"))
                ZE3->ZE3_DATA   := DataIso(JsVal(oJson, "date"))
                // Saldos podem vir null: gravam zero e ZE3_SALDOK indica se vieram
                ZE3->ZE3_SLDINI := JsVal(oJson, "openingBalance", "N")
                ZE3->ZE3_SLDFIM := JsVal(oJson, "closingBalance", "N")
                ZE3->ZE3_SLDBLQ := JsVal(oJson, "blockedBalance", "N")
                ZE3->ZE3_VARDIA := JsVal(oJson, "netChange", "N")
                ZE3->ZE3_SALDOK := IIf(lSaldoOk, "S", "N")
                ZE3->ZE3_QTDMOV := JsVal(oJson, "transactionCount", "N")
                ZE3->ZE3_QTDLAN := Len(aEntr)
                ZE3->ZE3_TOTCRE := nTotCre
                ZE3->ZE3_TOTDEB := nTotDeb
                ZE3->ZE3_STATUS := "1" // 1=Recebido 2=Processado 3=Erro
                ZE3->ZE3_MSGERR := ""
            ZE3->(MsUnlock())

            DbSelectArea("ZE4")
            For nI := 1 To Len(aEntr)
                oItem   := aEntr[nI]
                nValor  := JsVal(oItem, "value", "N")
                cDtLanc := JsVal(oItem, "entryDate")
                RecLock("ZE4", .T.)
                    ZE4->ZE4_FILIAL := xFilial("ZE4")
                    ZE4->ZE4_NUMCTR := cChave
                    ZE4->ZE4_ITEM   := StrZero(nI, TamSX3("ZE4_ITEM")[1])
                    ZE4->ZE4_DATA   := DataIso(cDtLanc)
                    ZE4->ZE4_HORA   := SubStr(cDtLanc, 12, 8)
                    // Direcao pelo sinal de value: + credito, - debito
                    ZE4->ZE4_TIPMOV := IIf(nValor >= 0, "C", "D")
                    ZE4->ZE4_VALOR  := Abs(nValor)
                    ZE4->ZE4_TPFIT  := JsVal(oItem, "type")
                    ZE4->ZE4_OPTYPE := JsVal(oItem, "operationType", "N")
                    ZE4->ZE4_SUBTIP := JsVal(oItem, "subtype", "N")
                    ZE4->ZE4_DESCRI := JsVal(oItem, "description")
                    ZE4->ZE4_DOCNUM := JsVal(oItem, "documentNumber")
                    ZE4->ZE4_STATUS := "1" // 1=Pendente 2=Processado 3=Conciliado 4=Erro
                ZE4->(MsUnlock())
            Next nI

        End Transaction
    Recover
        DisarmTransaction()
        aRet := {500, "Falha ao gravar extrato: " + cErroExe}
    End Sequence

    ErrorBlock(bErroAnt)
    RestArea(aArea)
Return aRet

/***********************************************************************
Autor: Otavio Barreiro
Data: 16/12/2026
Tipo: Integracao
Rotina: Financeiro
Funcao: RespOk
Info: Resposta de aceite no formato exigido pelo Ecuro (numctrl apos "numero de controle:")
************************************************************************/
Static Function RespOk(oRest, cNumCtrl)
    Local oResp := JsonObject():New()

    oResp["Codigo"]   := "201"
    oResp["Mensagem"] := "Pedido com sucesso, numero de controle: " + cNumCtrl
    oRest:SetStatus(201)
    oRest:SetResponse(EncodeUTF8(oResp:ToJson()))
    FreeObj(oResp)
Return Nil

/***********************************************************************
Autor: Otavio Barreiro
Data: 16/12/2026
Tipo: Integracao
Rotina: Financeiro
Funcao: RespErro
Info: Resposta de erro com errorCode/errorMessage (o Ecuro le o motivo em errorMessage)
************************************************************************/
Static Function RespErro(oRest, nCod, cMsg)
    Local oResp := JsonObject():New()

    oResp["errorCode"]    := nCod
    oResp["errorMessage"] := cMsg
    oRest:SetStatus(nCod)
    oRest:SetResponse(EncodeUTF8(oResp:ToJson()))
    FreeObj(oResp)
Return Nil

/***********************************************************************
Autor: Otavio Barreiro
Data: 16/12/2026
Tipo: Integracao
Rotina: Financeiro
Funcao: JsVal
Info: Le uma chave do JSON tratando null/ausente e convertendo para o tipo do campo
************************************************************************/
Static Function JsVal(oObj, cChave, cTipo)
    Local xVal := Nil

    Default cTipo := "C"

    If ValType(oObj) == "J"
        xVal := oObj[cChave]
    EndIf

    If cTipo == "N"
        If ValType(xVal) == "C"
            xVal := Val(StrTran(xVal, ",", "."))
        ElseIf ValType(xVal) <> "N"
            xVal := 0
        EndIf
    Else
        If ValType(xVal) == "N"
            xVal := cValToChar(xVal)
        ElseIf ValType(xVal) <> "C"
            xVal := ""
        EndIf
    EndIf
Return xVal

/***********************************************************************
Autor: Otavio Barreiro
Data: 16/12/2026
Tipo: Integracao
Rotina: Financeiro
Funcao: DataIso
Info: Converte "AAAA-MM-DD" ou "AAAA-MM-DDThh:mm:ss" em data. Invalida retorna data vazia
************************************************************************/
Static Function DataIso(cTexto)
    Local dData := CToD("")

    cTexto := AllTrim(cTexto)
    If Len(cTexto) >= 10 .And. SubStr(cTexto, 5, 1) == "-" .And. SubStr(cTexto, 8, 1) == "-"
        dData := SToD(SubStr(cTexto, 1, 4) + SubStr(cTexto, 6, 2) + SubStr(cTexto, 9, 2))
    EndIf
Return dData

/***********************************************************************
Autor: Otavio Barreiro
Data: 16/12/2026
Tipo: Integracao
Rotina: Financeiro
Funcao: IdClinica
Info: Extrai o ID da clinica do numctrl (<clinicId>-AAAA-MM-DD)
************************************************************************/
Static Function IdClinica(cNumCtrl)
    Local cRet := AllTrim(cNumCtrl)

    // Remove o sufixo "-AAAA-MM-DD" (11 caracteres) quando presente
    If Len(cRet) > 11 .And. !Empty(DataIso(Right(cRet, 10))) .And. SubStr(cRet, Len(cRet) - 10, 1) == "-"
        cRet := Left(cRet, Len(cRet) - 11)
    EndIf
Return cRet

/***********************************************************************
Autor: Otavio Barreiro
Data: 16/12/2026
Tipo: Integracao
Rotina: Financeiro
Funcao: SoAlfaNum
Info: Remove mascara do CNPJ mantendo digitos e letras maiusculas (CNPJ alfanumerico)
************************************************************************/
Static Function SoAlfaNum(cTexto)
    Local cRet := ""
    Local cCar := ""
    Local nI   := 0

    cTexto := Upper(cTexto)
    For nI := 1 To Len(cTexto)
        cCar := SubStr(cTexto, nI, 1)
        If IsDigit(cCar) .Or. (cCar >= "A" .And. cCar <= "Z")
            cRet += cCar
        EndIf
    Next nI
Return cRet
