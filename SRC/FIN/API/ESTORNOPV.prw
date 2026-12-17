#include "totvs.ch"
#include "restful.ch"

/*/{Protheus.doc} ESTORNOPV
Endpoint REST que recebe os eventos de estorno enviados pelo Ecuro.

URL.......: https://escritorio135422.protheus.cloudtotvs.com.br:4050/rest/ESTORNOPV
Metodo....: POST
Credencial: a mesma do RECEBEPV (Basic Auth do REST)

Versao inicial: apenas RECEBE. Nao grava nada.
 - Escreve o JSON recebido no console.log do AppServer (ConOut)
 - Devolve o proprio JSON na resposta, para conferencia no Postman
/*/

WSRESTFUL ESTORNOPV DESCRIPTION "Recebe estornos do Ecuro"
    WSMETHOD POST DESCRIPTION "Recebe um evento de estorno" WSSYNTAX "/ESTORNOPV"
END WSRESTFUL

WSMETHOD POST WSSERVICE ESTORNOPV
    Local cBody    := ::GetContent()   // JSON enviado pelo Ecuro (ou pelo Postman no teste)
    Local cAux     := ""
    Local oJson    := JsonObject():New()
    Local oResp    := JsonObject():New()
    Local cErro    := ""
    Local cNumCtrl := ""
    Local aRet     := {}

    ::SetContentType("application/json")

    // Registra no log do AppServer o que chegou
    ConOut("[ESTORNOPV] Recebido em " + DToC(Date()) + " " + Time())
    ConOut("[ESTORNOPV] " + cBody)

    // Corpo chega em UTF-8 (acentos); converte para o padrao do Protheus
    cAux := DecodeUTF8(cBody)
    If ValType(cAux) == "C"
        cBody := cAux
    EndIf

    // Confere se o conteudo e um JSON valido
    cErro := oJson:FromJson(cBody)
    If ValType(cErro) == "C"
        ConOut("[ESTORNOPV] JSON invalido: " + cErro)
        SetRestFault(400, "JSON invalido: " + cErro)
        FreeObj(oJson)
        FreeObj(oResp)
        Return .F.
    EndIf

    // Campos obrigatorios
    cNumCtrl := JsVal(oJson, "numctrl")
    If Empty(cNumCtrl)
        SetRestFault(400, "Campo obrigatorio nao informado: numctrl")
        FreeObj(oJson)
        FreeObj(oResp)
        Return .F.
    EndIf
    If ValType(oJson["itens"]) <> "A" .Or. Len(oJson["itens"]) == 0
        SetRestFault(400, "Campo obrigatorio nao informado: itens")
        FreeObj(oJson)
        FreeObj(oResp)
        Return .F.
    EndIf

    // Grava cabecalho (ZE1) e itens (ZE2). aRet = {nCodHttp, cStatus, cMensagem}
    aRet := GrvEstorno(oJson, cBody)

    If aRet[1] >= 400
        ConOut("[ESTORNOPV] Erro ao gravar " + cNumCtrl + ": " + aRet[3])
        SetRestFault(aRet[1], aRet[3])
        FreeObj(oJson)
        FreeObj(oResp)
        Return .F.
    EndIf

    oResp["status"]   := aRet[2]
    oResp["numctrl"]  := cNumCtrl
    oResp["mensagem"] := aRet[3]
    ::SetResponse(EncodeUTF8(oResp:ToJson()))

    ConOut("[ESTORNOPV] " + cNumCtrl + " -> " + aRet[2])

    FreeObj(oJson)
    FreeObj(oResp)
Return .T.

/***********************************************************************
Autor: Otavio Barreiro
Data: 15/12/2026
Tipo: Integracao
Rotina: Faturamento
Funcao: GrvEstorno
Info: Grava o estorno recebido do Ecuro nas tabelas ZE1 (cabecalho) e ZE2 (itens)
************************************************************************/
Static Function GrvEstorno(oJson, cBody)
    Local aArea    := GetArea()
    Local aRet     := {201, "gravado", "Estorno gravado com sucesso"}
    Local cNumCtrl := PadR(JsVal(oJson, "numctrl"), TamSX3("ZE1_NUMCTR")[1])
    Local oForma   := oJson["forma_devolucao"]
    Local oCli     := oJson["cliente"]
    Local oRef     := oJson["referencias"]
    Local aItens   := oJson["itens"]
    Local aDtEst   := DtHrJson(JsVal(oJson, "data_estorno"))
    Local aDtPag   := DtHrJson(JsVal(oJson, "data_pagamento_original"))
    Local oItem    := Nil
    Local nI       := 0
    Local bErroAnt := Nil
    Local cErroExe := ""
    Local cMotivo  := AllTrim(JsVal(oJson, "motivo"))

    // Objetos opcionais: se nao vierem, usa objeto vazio para nao dar erro na leitura
    If ValType(oForma) <> "J"
        oForma := JsonObject():New()
    EndIf
    If ValType(oCli) <> "J"
        oCli := JsonObject():New()
    EndIf
    If ValType(oRef) <> "J"
        oRef := JsonObject():New()
    EndIf

    // Evita duplicidade: o mesmo numctrl reenviado nao e gravado de novo
    DbSelectArea("ZE1")
    ZE1->(DbSetOrder(1)) // ZE1_FILIAL+ZE1_NUMCTR
    If ZE1->(DbSeek(xFilial("ZE1") + cNumCtrl))
        RestArea(aArea)
        Return {200, "duplicado", "Estorno ja recebido anteriormente"}
    EndIf

    // Captura erro de execucao para devolver 500 ao inves de derrubar a thread
    bErroAnt := ErrorBlock({|oErr| cErroExe := oErr:Description, Break(oErr)})

    Begin Sequence
        Begin Transaction

            RecLock("ZE1", .T.)
                ZE1->ZE1_FILIAL := xFilial("ZE1")
                ZE1->ZE1_NUMCTR := cNumCtrl
                ZE1->ZE1_CTRORI := JsVal(oJson, "numctrl_origem")
                ZE1->ZE1_CTRREV := JsVal(oJson, "numctrl_estorno_revertido")
                ZE1->ZE1_CNPJ   := SoNumeros(JsVal(oJson, "cnpj_clinica"))
                ZE1->ZE1_OPERAC := JsVal(oJson, "operacao")
                ZE1->ZE1_TPLANC := JsVal(oJson, "tipo_lancamento")
                ZE1->ZE1_DTESTO := aDtEst[1]
                ZE1->ZE1_HRESTO := aDtEst[2]
                ZE1->ZE1_DTPGOR := aDtPag[1]
                ZE1->ZE1_HRPGOR := aDtPag[2]
                ZE1->ZE1_VLREST := JsVal(oJson, "valor_estornado", "N")
                ZE1->ZE1_VLORIT := JsVal(oJson, "valor_original_item", "N")
                ZE1->ZE1_VLORLT := JsVal(oJson, "valor_original_lote", "N")
                ZE1->ZE1_PARCIA := IIf(JsVal(oJson, "estorno_parcial", "L"), "S", "N")
                ZE1->ZE1_FPGORI := JsVal(oJson, "forma_pagamento_original")
                ZE1->ZE1_CODDEV := JsVal(oForma, "codigo")
                ZE1->ZE1_DESDEV := JsVal(oForma, "descricao")
                // Motivo: primeiros 254 caracteres no MOTIVO, o restante no MOTIV2
                ZE1->ZE1_MOTIVO := SubStr(cMotivo, 1, 254)
                ZE1->ZE1_MOTIV2 := SubStr(cMotivo, 255)
                ZE1->ZE1_USUARI := JsVal(oJson, "usuario")
                ZE1->ZE1_IDCLI  := JsVal(oCli, "id_cliente")
                ZE1->ZE1_CGCCLI := SoNumeros(JsVal(oCli, "cpf_cnpj"))
                ZE1->ZE1_NOMCLI := JsVal(oCli, "nome_completo")
                ZE1->ZE1_NREDUZ := JsVal(oCli, "nome_abreviado")
                ZE1->ZE1_IDPAG  := JsVal(oRef, "id_pagamento")
                ZE1->ZE1_IDPAGR := JsVal(oRef, "id_pagamento_raiz")
                ZE1->ZE1_DTINC  := Date()
                ZE1->ZE1_HRINC  := Time()
            ZE1->(MsUnlock())

            DbSelectArea("ZE2")
            For nI := 1 To Len(aItens)
                oItem := aItens[nI]
                If ValType(oItem) <> "J"
                    Loop
                EndIf
                RecLock("ZE2", .T.)
                    ZE2->ZE2_FILIAL := xFilial("ZE2")
                    ZE2->ZE2_NUMCTR := cNumCtrl
                    ZE2->ZE2_ITEM   := nI   // campo numerico (N 2)
                    ZE2->ZE2_IDITEM := JsVal(oItem, "id_item")
                    ZE2->ZE2_OPERAC := JsVal(oItem, "operacao")
                    ZE2->ZE2_PRODUT := JsVal(oItem, "produto")
                    ZE2->ZE2_VALOR  := JsVal(oItem, "valor", "N")
                    ZE2->ZE2_DESCRI := JsVal(oItem, "descricao")
                ZE2->(MsUnlock())
            Next nI

        End Transaction
    Recover
        DisarmTransaction()
        aRet := {500, "erro", "Falha ao gravar: " + cErroExe}
    End Sequence

    ErrorBlock(bErroAnt)
    RestArea(aArea)
Return aRet

/***********************************************************************
Autor: Otavio Barreiro
Data: 15/12/2026
Tipo: Integracao
Rotina: Faturamento
Funcao: JsVal
Info: Le uma chave do JSON tratando null/ausente e convertendo para o tipo do campo
************************************************************************/
Static Function JsVal(oObj, cChave, cTipo)
    Local xVal := Nil

    Default cTipo := "C"

    If ValType(oObj) == "J"
        xVal := oObj[cChave]
    EndIf

    Do Case
        Case cTipo == "N"
            If ValType(xVal) == "C"
                xVal := Val(StrTran(xVal, ",", "."))
            ElseIf ValType(xVal) <> "N"
                xVal := 0
            EndIf
        Case cTipo == "L"
            If ValType(xVal) == "C"
                xVal := Lower(AllTrim(xVal)) $ "true|s|1"
            ElseIf ValType(xVal) <> "L"
                xVal := .F.
            EndIf
        OtherWise
            // null vira vazio; numero (ex.: forma_devolucao.codigo) vira texto
            If ValType(xVal) == "N"
                xVal := cValToChar(xVal)
            ElseIf ValType(xVal) <> "C"
                xVal := ""
            EndIf
    EndCase
Return xVal

/***********************************************************************
Autor: Otavio Barreiro
Data: 15/12/2026
Tipo: Integracao
Rotina: Faturamento
Funcao: DtHrJson
Info: Converte "dd/mm/aaaa hh:mm:ss" em {data, "hh:mm:ss"}, sem depender do SET DATE
************************************************************************/
Static Function DtHrJson(cDtHr)
    Local dData := CToD("")
    Local cHora := ""

    cDtHr := AllTrim(cDtHr)
    If Len(cDtHr) >= 10
        dData := SToD(SubStr(cDtHr, 7, 4) + SubStr(cDtHr, 4, 2) + SubStr(cDtHr, 1, 2))
        cHora := AllTrim(SubStr(cDtHr, 12, 8))
    EndIf
Return {dData, cHora}

/***********************************************************************
Autor: Otavio Barreiro
Data: 15/12/2026
Tipo: Integracao
Rotina: Faturamento
Funcao: SoNumeros
Info: Remove pontuacao/espacos de CPF ou CNPJ, mantendo apenas os digitos
************************************************************************/
Static Function SoNumeros(cTexto)
    Local cRet := ""
    Local nI   := 0

    // Percorre o texto e mantem so 0-9 (descarta . / - espacos e qualquer outro caractere)
    For nI := 1 To Len(cTexto)
        If IsDigit(SubStr(cTexto, nI, 1))
            cRet += SubStr(cTexto, nI, 1)
        EndIf
    Next nI
Return cRet
