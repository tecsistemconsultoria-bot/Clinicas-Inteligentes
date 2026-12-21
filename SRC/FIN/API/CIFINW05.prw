#include "totvs.ch"
#include "restful.ch"

/*/{Protheus.doc} CIFINW05
Endpoint REST que recebe os documentos a pagar enviados pelo Ecuro
e grava na tabela intermediaria ZE5 (cabecalho) / ZE6 (parcelas).

URL.......: https://escritorio135422.protheus.cloudtotvs.com.br:4050/rest/TITULOPAGAR
Metodo....: POST
Credencial: a mesma do RecebeDE (Basic Auth do REST)

Um evento = um titulo SE2 = uma parcela. Operacoes INCLUSAO e CANCELAMENTO.
A geracao/cancelamento do titulo na SE2 fica para a segunda etapa (processar os dados), lendo ZE5 com status 1.

Respostas (contrato da secao 2 da especificacao Ecuro):
 201 {"Codigo":"201","Mensagem":"Pedido com sucesso, numero de controle: <numctrl>"}
 400 {"errorCode":400,"errorMessage":"Json ja enviado com este numero de controle: <numctrl>"}
 400 {"errorCode":400,"errorMessage":"<motivo da recusa>"}
 500 {"errorCode":500,"errorMessage":"<erro de gravacao>"}

@type  User Function
@since 17/12/2026
/*/
User Function CIFINW05()
Return

WSRESTFUL TITULOPAGAR DESCRIPTION "Recebe documentos a pagar do Ecuro"
    WSMETHOD POST DESCRIPTION "Recebe um evento de titulo a pagar" WSSYNTAX "/TITULOPAGAR"
END WSRESTFUL

WSMETHOD POST WSSERVICE TITULOPAGAR
    Local cBody    := ::GetContent()
    Local cAux     := ""
    Local oJson    := JsonObject():New()
    Local cErro    := ""
    Local cNumCtrl := ""
    Local aRet     := {}
    Local aJaRec   := {}

    ::SetContentType("application/json")

    ConOut("[TITULOPAGAR] Recebido em " + DToC(Date()) + " " + Time())
    ConOut("[TITULOPAGAR] " + cBody)

    // Corpo chega em UTF-8; converte para o padrao do Protheus
    cAux := DecodeUTF8(cBody)
    If ValType(cAux) == "C"
        cBody := cAux
    EndIf

    cErro := oJson:FromJson(cBody)
    If ValType(cErro) == "C"
        ConOut("[TITULOPAGAR] JSON invalido: " + cErro)
        RespErro(Self, 400, "JSON invalido: " + cErro)
        FreeObj(oJson)
        Return .T.
    EndIf

    cNumCtrl := AllTrim(JsVal(oJson, "numctrl"))

    // Mesmo numctrl reenviado. aJaRec = {lExiste, cStatus, cMsgErro}
    aJaRec := JaRecebido(cNumCtrl)
    If aJaRec[1]
        If aJaRec[2] == "4"
            // Ja recusado antes: repete a mesma recusa
            RespErro(Self, 400, aJaRec[3])
        Else
            // Ja aceito antes: Ecuro trata como aceito
            RespErro(Self, 400, "Json ja enviado com este numero de controle: " + cNumCtrl)
        EndIf
        ConOut("[TITULOPAGAR] " + cNumCtrl + " -> ja recebido")
        FreeObj(oJson)
        Return .T.
    EndIf

    // Validacoes de negocio (recusa = 400 com errorMessage, nunca 404/405)
    cErro := ValidaTit(oJson, cNumCtrl)
    If !Empty(cErro)
        ConOut("[TITULOPAGAR] Recusado " + cNumCtrl + ": " + cErro)
        // Todo evento recebido fica na tabela de entrada, inclusive o recusado (status 4)
        If !Empty(cNumCtrl) .And. Len(cNumCtrl) <= TamSX3("ZE5_NUMCTR")[1]
            GrvTitulo(oJson, cNumCtrl, cErro)
        EndIf
        RespErro(Self, 400, cErro)
        FreeObj(oJson)
        Return .T.
    EndIf

    // Grava ZE5/ZE6. aRet = {nCodHttp, cMensagem}
    aRet := GrvTitulo(oJson, cNumCtrl, "")

    If aRet[1] >= 400
        ConOut("[TITULOPAGAR] " + cNumCtrl + " -> " + cValToChar(aRet[1]) + " " + aRet[2])
        RespErro(Self, aRet[1], aRet[2])
    Else
        ConOut("[TITULOPAGAR] " + cNumCtrl + " -> gravado")
        RespOk(Self, cNumCtrl)
    EndIf

    FreeObj(oJson)
Return .T.

/***********************************************************************
Autor: Otavio Barreiro
Data: 17/12/2026
Tipo: Integracao
Rotina: Financeiro
Funcao: JaRecebido
Info: Verifica se o numctrl ja foi gravado na ZE5 (idempotencia). Retorna {lExiste, cStatus, cMsgErro}
************************************************************************/
Static Function JaRecebido(cNumCtrl)
    Local aArea := GetArea()
    Local aRet  := {.F., "", ""}

    If Empty(cNumCtrl) .Or. Len(cNumCtrl) > TamSX3("ZE5_NUMCTR")[1]
        Return aRet
    EndIf

    DbSelectArea("ZE5")
    ZE5->(DbSetOrder(1)) // ZE5_FILIAL+ZE5_NUMCTR
    If ZE5->(DbSeek(xFilial("ZE5") + PadR(cNumCtrl, TamSX3("ZE5_NUMCTR")[1])))
        aRet := {.T., ZE5->ZE5_STATUS, AllTrim(ZE5->ZE5_MSGERR)}
    EndIf

    RestArea(aArea)
Return aRet

/***********************************************************************
Autor: Otavio Barreiro
Data: 17/12/2026
Tipo: Integracao
Rotina: Financeiro
Funcao: ValidaTit
Info: Valida o evento. Retorna o motivo da recusa ou vazio
************************************************************************/
Static Function ValidaTit(oJson, cNumCtrl)
    Local cErro   := ""
    Local cOper   := Upper(AllTrim(JsVal(oJson, "operacao")))
    Local cFilDes := AllTrim(JsVal(oJson, "filial"))

    Do Case
        Case Empty(cNumCtrl)
            cErro := "Campo obrigatorio nao informado: numctrl"
        Case Len(cNumCtrl) > TamSX3("ZE5_NUMCTR")[1]
            cErro := "Campo numctrl maior que o permitido (" + cValToChar(TamSX3("ZE5_NUMCTR")[1]) + ")"
        // Comparacao exata: o operador $ aceitaria valor parcial
        Case aScan({"INCLUSAO", "CANCELAMENTO"}, {|x| x == cOper}) == 0
            cErro := "Campo operacao invalido (esperado INCLUSAO ou CANCELAMENTO): " + cOper
        Case Empty(cFilDes)
            cErro := "Campo obrigatorio nao informado: filial"
        Case !FWFilExist(cEmpAnt, cFilDes)
            cErro := "Filial nao encontrada no Protheus: " + cFilDes
    EndCase

    If Empty(cErro)
        If cOper == "CANCELAMENTO"
            cErro := ValidaCanc(oJson)
        Else
            cErro := ValidaInc(oJson, cFilDes)
        EndIf
    EndIf
Return cErro

/***********************************************************************
Autor: Otavio Barreiro
Data: 17/12/2026
Tipo: Integracao
Rotina: Financeiro
Funcao: ValidaInc
Info: Validacoes da INCLUSAO: campos obrigatorios e cadastros (SA2, SED, CTT)
************************************************************************/
Static Function ValidaInc(oJson, cFilDes)
    Local aArea   := GetArea()
    Local cErro   := ""
    Local oForn   := JsObj(oJson, "fornecedor")
    Local oDoc    := JsObj(oJson, "documento")
    Local oPag    := JsObj(oJson, "pagamento")
    Local oRef    := JsObj(oJson, "referencias")
    Local aParc   := oJson["parcelas"]
    Local cPagad  := Upper(AllTrim(JsVal(oJson, "pagador")))
    Local cForn   := AllTrim(JsVal(oForn, "codigo"))
    Local cLoja   := AllTrim(JsVal(oForn, "loja"))
    Local cNatur  := AllTrim(JsVal(oJson, "natureza"))
    Local cCCusto := AllTrim(JsVal(oJson, "centro_custo"))

    Do Case
        Case Empty(SoAlfaNum(JsVal(oJson, "cnpj_clinica")))
            cErro := "Campo obrigatorio nao informado: cnpj_clinica"
        Case aScan({"TOTVS", "ECURO"}, {|x| x == cPagad}) == 0
            cErro := "Campo pagador invalido (esperado TOTVS ou ECURO): " + cPagad
        Case Empty(SoAlfaNum(JsVal(oForn, "cpf_cnpj")))
            cErro := "Campo obrigatorio nao informado: fornecedor.cpf_cnpj"
        Case Empty(cForn) .Or. Empty(cLoja)
            cErro := "Campo obrigatorio nao informado: fornecedor.codigo/fornecedor.loja"
        Case Empty(JsVal(oDoc, "tipo"))
            cErro := "Campo obrigatorio nao informado: documento.tipo"
        Case JsVal(oDoc, "total", "N") <= 0
            cErro := "Campo documento.total deve ser maior que zero"
        Case Empty(cNatur)
            cErro := "Campo obrigatorio nao informado: natureza"
        Case Empty(cCCusto)
            cErro := "Campo obrigatorio nao informado: centro_custo"
        Case Len(AllTrim(JsVal(oJson, "competencia"))) <> 7
            cErro := "Campo competencia invalido (esperado MM/AAAA)"
        Case ValType(aParc) <> "A" .Or. Len(aParc) <> 1 .Or. ValType(aParc[1]) <> "J"
            cErro := "Campo parcelas deve ter exatamente 1 item"
        Case Empty(JsVal(aParc[1], "numero"))
            cErro := "Campo obrigatorio nao informado: parcelas[0].numero"
        Case Empty(DataBr(JsVal(aParc[1], "vencimento")))
            cErro := "Campo parcelas[0].vencimento invalido (esperado DD/MM/AAAA)"
        Case JsVal(aParc[1], "valor", "N") <= 0
            cErro := "Campo parcelas[0].valor deve ser maior que zero"
        Case cPagad == "ECURO" .And. ValType(oJson["pagamento"]) <> "J"
            cErro := "Campo pagamento obrigatorio quando pagador = ECURO"
        Case cPagad == "ECURO" .And. Empty(DataBr(JsVal(oPag, "data")))
            cErro := "Campo pagamento.data invalido (esperado DD/MM/AAAA)"
        Case cPagad == "ECURO" .And. JsVal(oPag, "valor", "N") <= 0
            cErro := "Campo pagamento.valor deve ser maior que zero"
        Case cPagad == "ECURO" .And. aScan({"boleto", "pix", "ted", "arquivo_banco"}, {|x| x == Lower(AllTrim(JsVal(oPag, "metodo")))}) == 0
            cErro := "Campo pagamento.metodo invalido (esperado boleto, pix, ted ou arquivo_banco)"
        Case Empty(JsVal(oRef, "id_clinica")) .Or. Empty(JsVal(oRef, "clinic_group_id")) .Or. ;
             Empty(JsVal(oRef, "books_payable_id")) .Or. Empty(JsVal(oRef, "id_conta"))
            cErro := "Campo obrigatorio nao informado: referencias (id_clinica, clinic_group_id, books_payable_id, id_conta)"
    EndCase

    // Cadastros na filial de destino do titulo
    If Empty(cErro)
        SA2->(DbSetOrder(1)) // A2_FILIAL+A2_COD+A2_LOJA
        SED->(DbSetOrder(1)) // ED_FILIAL+ED_CODIGO
        CTT->(DbSetOrder(1)) // CTT_FILIAL+CTT_CUSTO
        If !SA2->(DbSeek(xFilial("SA2", cFilDes) + PadR(cForn, TamSX3("A2_COD")[1]) + PadR(cLoja, TamSX3("A2_LOJA")[1])))
            cErro := "Fornecedor nao encontrado no Protheus: " + cForn + "/" + cLoja
        ElseIf SA2->A2_MSBLQL == "1"
            cErro := "Fornecedor bloqueado no Protheus: " + cForn + "/" + cLoja
        ElseIf !SED->(DbSeek(xFilial("SED", cFilDes) + PadR(cNatur, TamSX3("ED_CODIGO")[1])))
            cErro := "Natureza nao encontrada no Protheus: " + cNatur
        ElseIf !CTT->(DbSeek(xFilial("CTT", cFilDes) + PadR(cCCusto, TamSX3("CTT_CUSTO")[1])))
            cErro := "Centro de custo nao encontrado no Protheus: " + cCCusto
        EndIf
    EndIf

    RestArea(aArea)
Return cErro

/***********************************************************************
Autor: Otavio Barreiro
Data: 17/12/2026
Tipo: Integracao
Rotina: Financeiro
Funcao: ValidaCanc
Info: Validacoes do CANCELAMENTO: inclusao de origem existe, nao cancelada e nao paga
************************************************************************/
Static Function ValidaCanc(oJson)
    Local aArea   := GetArea()
    Local cErro   := ""
    Local cOrigem := AllTrim(JsVal(oJson, "numctrl_origem"))
    Local cChave  := ""

    If Empty(cOrigem)
        Return "Campo obrigatorio nao informado: numctrl_origem"
    EndIf
    cChave := PadR(cOrigem, TamSX3("ZE5_NUMCTR")[1])

    DbSelectArea("ZE5")
    ZE5->(DbSetOrder(1)) // ZE5_FILIAL+ZE5_NUMCTR
    // Inclusao recusada (status 4) nao conta como origem valida
    If !ZE5->(DbSeek(xFilial("ZE5") + cChave)) .Or. AllTrim(ZE5->ZE5_OPERAC) <> "INCLUSAO" .Or. ZE5->ZE5_STATUS == "4"
        cErro := "Inclusao de origem nao encontrada: " + cOrigem
    ElseIf AllTrim(ZE5->ZE5_PAGADO) == "ECURO"
        // Titulo pago pelo Ecuro e criado ja baixado
        cErro := "Titulo ja pago (pagador ECURO), cancelamento nao permitido: " + cOrigem
    ElseIf TitPago(ZE5->ZE5_FILDES, ZE5->ZE5_PREFIX, ZE5->ZE5_NUMTIT, ZE5->ZE5_PARCEL, ZE5->ZE5_TIPTIT, ZE5->ZE5_FORNEC, ZE5->ZE5_FORLOJ)
        cErro := "Titulo ja pago no Protheus, cancelamento nao permitido: " + cOrigem
    Else
        // Cancelamento anterior aceito (ignora cancelamentos recusados)
        ZE5->(DbSetOrder(2)) // ZE5_FILIAL+ZE5_CTRORI
        ZE5->(DbSeek(xFilial("ZE5") + cChave))
        While ZE5->(!Eof()) .And. ZE5->(ZE5_FILIAL + ZE5_CTRORI) == xFilial("ZE5") + cChave
            If ZE5->ZE5_STATUS <> "4"
                cErro := "Inclusao ja cancelada pelo numero de controle: " + AllTrim(ZE5->ZE5_NUMCTR)
                Exit
            EndIf
            ZE5->(DbSkip())
        EndDo
    EndIf

    RestArea(aArea)
Return cErro

/***********************************************************************
Autor: Otavio Barreiro
Data: 17/12/2026
Tipo: Integracao
Rotina: Financeiro
Funcao: TitPago
Info: Indica se o titulo gerado na SE2 ja teve baixa (total ou parcial)
************************************************************************/
Static Function TitPago(cFilDes, cPrefixo, cNum, cParcela, cTipo, cForn, cLoja)
    Local aArea := GetArea()
    Local lRet  := .F.

    // Titulo ainda nao gerado pelo processamento
    If Empty(cNum)
        Return .F.
    EndIf

    SE2->(DbSetOrder(1)) // E2_FILIAL+E2_PREFIXO+E2_NUM+E2_PARCELA+E2_TIPO+E2_FORNECE+E2_LOJA
    If SE2->(DbSeek(xFilial("SE2", cFilDes) + ;
            PadR(cPrefixo, TamSX3("E2_PREFIXO")[1]) + PadR(cNum, TamSX3("E2_NUM")[1]) + ;
            PadR(cParcela, TamSX3("E2_PARCELA")[1]) + PadR(cTipo, TamSX3("E2_TIPO")[1]) + ;
            PadR(AllTrim(cForn), TamSX3("E2_FORNECE")[1]) + PadR(AllTrim(cLoja), TamSX3("E2_LOJA")[1])))
        lRet := SE2->E2_SALDO < SE2->E2_VALOR
    EndIf

    RestArea(aArea)
Return lRet

/***********************************************************************
Autor: Otavio Barreiro
Data: 17/12/2026
Tipo: Integracao
Rotina: Financeiro
Funcao: GrvTitulo
Info: Grava o evento nas tabelas ZE5 (cabecalho) e ZE6 (parcelas). cRecusa preenchido = grava como recusado
************************************************************************/
Static Function GrvTitulo(oJson, cNumCtrl, cRecusa)
    Local aArea    := GetArea()
    Local aRet     := {201, "Titulo gravado com sucesso"}
    Local cChave   := PadR(cNumCtrl, TamSX3("ZE5_NUMCTR")[1])
    Local oForn    := JsObj(oJson, "fornecedor")
    Local oDoc     := JsObj(oJson, "documento")
    Local oPed     := JsObj(oJson, "pedido_ecuro")
    Local oPag     := JsObj(oJson, "pagamento")
    Local oRef     := JsObj(oJson, "referencias")
    Local aParc    := oJson["parcelas"]
    Local aDtApr   := DtHrBr(JsVal(oPed, "aprovado_em"))
    Local cHist    := AllTrim(JsVal(oJson, "historico"))
    Local oItem    := Nil
    Local nI       := 0
    Local bErroAnt := Nil
    Local cErroExe := ""

    If ValType(aParc) <> "A"
        aParc := {}
    EndIf

    bErroAnt := ErrorBlock({|oErr| cErroExe := oErr:Description, Break(oErr)})

    Begin Sequence
        Begin Transaction

            RecLock("ZE5", .T.)
                ZE5->ZE5_FILIAL := xFilial("ZE5")
                ZE5->ZE5_NUMCTR := cChave
                ZE5->ZE5_OPERAC := Upper(JsVal(oJson, "operacao"))
                ZE5->ZE5_CTRORI := JsVal(oJson, "numctrl_origem")
                ZE5->ZE5_CNPJ   := SoAlfaNum(JsVal(oJson, "cnpj_clinica"))
                ZE5->ZE5_FILDES := JsVal(oJson, "filial")
                ZE5->ZE5_PAGADO := Upper(JsVal(oJson, "pagador"))
                // Fornecedor
                ZE5->ZE5_FORCGC := SoAlfaNum(JsVal(oForn, "cpf_cnpj"))
                ZE5->ZE5_FORNOM := JsVal(oForn, "nome")
                ZE5->ZE5_FORNEC := JsVal(oForn, "codigo")
                ZE5->ZE5_FORLOJ := JsVal(oForn, "loja")
                // Documento
                ZE5->ZE5_DOCTIP := JsVal(oDoc, "tipo")
                ZE5->ZE5_DOCNUM := JsVal(oDoc, "numero")
                ZE5->ZE5_DOCSER := JsVal(oDoc, "serie")
                ZE5->ZE5_CHVNFE := JsVal(oDoc, "chave_acesso")
                ZE5->ZE5_DTEMIS := DataBr(JsVal(oDoc, "emissao"))
                ZE5->ZE5_VLRTOT := JsVal(oDoc, "total", "N")
                ZE5->ZE5_DOCPAR := JsVal(oDoc, "parcela")
                // Classificacao
                ZE5->ZE5_NATURE := JsVal(oJson, "natureza")
                ZE5->ZE5_CCUSTO := JsVal(oJson, "centro_custo")
                ZE5->ZE5_COMPET := JsVal(oJson, "competencia")
                // Pedido de compra Ecuro
                ZE5->ZE5_PEDID  := JsVal(oPed, "id")
                ZE5->ZE5_PEDNUM := JsVal(oPed, "numero")
                ZE5->ZE5_PEDAPR := JsVal(oPed, "aprovado_por")
                ZE5->ZE5_PEDDTA := aDtApr[1]
                ZE5->ZE5_PEDHRA := aDtApr[2]
                // Pagamento ja feito pelo Ecuro (pagador = ECURO)
                ZE5->ZE5_PAGDT  := DataBr(JsVal(oPag, "data"))
                ZE5->ZE5_PAGVLR := JsVal(oPag, "valor", "N")
                ZE5->ZE5_PAGMET := Lower(JsVal(oPag, "metodo"))
                ZE5->ZE5_PAGDOC := JsVal(oPag, "documento")
                // Historico: primeiros 254 caracteres
                ZE5->ZE5_HIST   := SubStr(cHist, 1, 254)
                ZE5->ZE5_USUARI := JsVal(oJson, "usuario")
                // Referencias Ecuro
                ZE5->ZE5_IDCLIN := JsVal(oRef, "id_clinica")
                ZE5->ZE5_IDGRUP := JsVal(oRef, "clinic_group_id")
                ZE5->ZE5_IDBOOK := JsVal(oRef, "books_payable_id")
                ZE5->ZE5_IDCONT := JsVal(oRef, "id_conta")
                // Controle do processamento (titulo SE2 preenchido na segunda etapa)
                ZE5->ZE5_STATUS := IIf(Empty(cRecusa), "1", "4") // 1=Recebido 2=Processado 3=Erro 4=Recusado
                ZE5->ZE5_MSGERR := cRecusa
                ZE5->ZE5_DTINC  := Date()
                ZE5->ZE5_HRINC  := Time()
            ZE5->(MsUnlock())

            DbSelectArea("ZE6")
            For nI := 1 To Len(aParc)
                oItem := aParc[nI]
                If ValType(oItem) <> "J"
                    Loop
                EndIf
                RecLock("ZE6", .T.)
                    ZE6->ZE6_FILIAL := xFilial("ZE6")
                    ZE6->ZE6_NUMCTR := cChave
                    ZE6->ZE6_ITEM   := StrZero(nI, TamSX3("ZE6_ITEM")[1])
                    ZE6->ZE6_PARCEL := JsVal(oItem, "numero")
                    ZE6->ZE6_VENCTO := DataBr(JsVal(oItem, "vencimento"))
                    ZE6->ZE6_VALOR  := JsVal(oItem, "valor", "N")
                    ZE6->ZE6_CODBAR := JsVal(oItem, "codigo_barras")
                ZE6->(MsUnlock())
            Next nI

        End Transaction
    Recover
        DisarmTransaction()
        aRet := {500, "Falha ao gravar titulo: " + cErroExe}
    End Sequence

    ErrorBlock(bErroAnt)
    RestArea(aArea)
Return aRet

/***********************************************************************
Autor: Otavio Barreiro
Data: 17/12/2026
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
Data: 17/12/2026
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
Data: 17/12/2026
Tipo: Integracao
Rotina: Financeiro
Funcao: JsObj
Info: Retorna o objeto filho do JSON ou um objeto vazio quando vier null/ausente
************************************************************************/
Static Function JsObj(oObj, cChave)
    Local oRet := Nil

    If ValType(oObj) == "J"
        oRet := oObj[cChave]
    EndIf
    If ValType(oRet) <> "J"
        oRet := JsonObject():New()
    EndIf
Return oRet

/***********************************************************************
Autor: Otavio Barreiro
Data: 17/12/2026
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
Data: 17/12/2026
Tipo: Integracao
Rotina: Financeiro
Funcao: DataBr
Info: Converte "DD/MM/AAAA" em data, sem depender do SET DATE. Invalida retorna vazia
************************************************************************/
Static Function DataBr(cTexto)
    Local dData := CToD("")

    cTexto := AllTrim(cTexto)
    If Len(cTexto) >= 10 .And. SubStr(cTexto, 3, 1) == "/" .And. SubStr(cTexto, 6, 1) == "/"
        dData := SToD(SubStr(cTexto, 7, 4) + SubStr(cTexto, 4, 2) + SubStr(cTexto, 1, 2))
    EndIf
Return dData

/***********************************************************************
Autor: Otavio Barreiro
Data: 17/12/2026
Tipo: Integracao
Rotina: Financeiro
Funcao: DtHrBr
Info: Converte "DD/MM/AAAA HH:mm:ss" em {data, "HH:mm:ss"}
************************************************************************/
Static Function DtHrBr(cTexto)
    cTexto := AllTrim(cTexto)
Return {DataBr(cTexto), AllTrim(SubStr(cTexto, 12, 8))}

/***********************************************************************
Autor: Otavio Barreiro
Data: 17/12/2026
Tipo: Integracao
Rotina: Financeiro
Funcao: SoAlfaNum
Info: Remove mascara de CPF/CNPJ mantendo digitos e letras maiusculas (CNPJ alfanumerico)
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
