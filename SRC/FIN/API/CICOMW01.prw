#include "totvs.ch"
#include "restful.ch"

/*/{Protheus.doc} CICOMW01
Endpoint REST que recebe documentos de entrada e grava nas tabelas intermediarias
ZE7 (cabecalho) / ZE8 (itens) com status 1. Nao gera a nota: a geracao e feita
separadamente pela U_CICOMW02, chamada em outro ponto.

URL.......: /rest/PRENOTA
Metodo....: POST

 Itens sem TES  -> a CICOMW02 gera a pre-nota (MATA140), sem classificar
 Itens com TES  -> a CICOMW02 gera o documento de entrada classificado (MATA103)
 A TES deve vir em todos os itens ou em nenhum.
 Sem codigo/loja do fornecedor, a API localiza o fornecedor na SA2 pelo CNPJ antes de gravar.

 numctrl gerado pela API (NF-000001, NF-000002...), sequencial por filial. O enviado no JSON e ignorado.
 Reenvio da mesma nota (CNPJ + numero + serie): aguardando (1) ou gerada (2) e recusado; com
 erro/recusa (3/4) ganha numctrl novo e o registro anterior fica como historico, sem alteracao.

Respostas:
 201 {"Codigo":"201","Mensagem":"Documento recebido com sucesso, numero de controle: <numctrl>","numctrl":"..."}
 400 {"errorCode":400,"errorMessage":"<motivo da recusa>"}
 500 {"errorCode":500,"errorMessage":"<erro de gravacao>"}

@type  User Function
@since 21/12/2026
/*/
User Function CICOMW01()
Return

WSRESTFUL PRENOTA DESCRIPTION "Recebe documentos de entrada (pre-nota)"
    WSMETHOD POST DESCRIPTION "Inclui pre-nota ou documento classificado" WSSYNTAX "/PRENOTA"
END WSRESTFUL

WSMETHOD POST WSSERVICE PRENOTA
    Local cBody    := ::GetContent()
    Local cAux     := ""
    Local oJson    := JsonObject():New()
    Local cErro    := ""
    Local cNumCtrl := ""
    Local cTrava   := ""
    Local cFilDes  := ""
    Local cCgc     := ""
    Local cDoc     := ""
    Local cSerie   := ""
    Local cForn    := ""
    Local cLoja    := ""
    Local nTenta   := 0
    Local lTravou  := .F.
    Local aNum     := {}
    Local aRet     := {}

    ::SetContentType("application/json")

    ConOut("[PRENOTA] Recebido em " + DToC(Date()) + " " + Time())

    // Corpo chega em UTF-8; converte para o padrao do Protheus
    cAux := DecodeUTF8(cBody)
    If ValType(cAux) == "C"
        cBody := cAux
    EndIf

    cErro := oJson:FromJson(cBody)
    If ValType(cErro) == "C"
        RespErro(Self, 400, "JSON invalido: " + cErro)
        FreeObj(oJson)
        Return .T.
    EndIf

    // Dados que identificam a nota. Sem eles nao ha como checar duplicidade nem gerar o numctrl,
    // entao a recusa e feita sem gravar. A filial compoe a chave (ZE7/ZE8 exclusivas)
    cFilDes := AllTrim(JsVal(oJson, "filial"))
    cCgc    := SoAlfaNum(JsVal(JsObj(oJson, "fornecedor"), "cpf_cnpj"))
    cDoc    := NumDoc(JsVal(JsObj(oJson, "documento"), "numero"))
    cSerie  := AllTrim(JsVal(JsObj(oJson, "documento"), "serie"))

    Do Case
        Case Empty(cFilDes)
            cErro := "Campo obrigatorio nao informado: filial"
        Case !FWFilExist(cEmpAnt, cFilDes)
            cErro := "Filial nao encontrada no Protheus: " + cFilDes
        Case Empty(cCgc)
            cErro := "Campo obrigatorio nao informado: fornecedor.cpf_cnpj"
        Case Len(cCgc) > TamSX3("ZE7_CGC")[1]
            cErro := "Campo fornecedor.cpf_cnpj maior que o permitido: " + cCgc
        Case Empty(cDoc)
            cErro := "Campo obrigatorio nao informado: documento.numero"
        Case Len(cDoc) > TamSX3("ZE7_DOC")[1]
            cErro := "Campo documento.numero maior que o permitido: " + cDoc
        Case Len(cSerie) > TamSX3("ZE7_SERIE")[1]
            cErro := "Campo documento.serie maior que o permitido: " + cSerie
    EndCase

    If !Empty(cErro)
        RespErro(Self, 400, cErro)
        FreeObj(oJson)
        Return .T.
    EndIf

    // Trava por filial: a sequencia do numctrl e a gravacao nao podem correr em paralelo.
    // Outro envio da mesma filial em andamento: aguarda ate 30s
    cTrava := "CICOMW01_" + cFilDes
    While !(lTravou := LockByName(cTrava, .T., .F.)) .And. nTenta < 30
        nTenta++
        Sleep(1000)
    EndDo
    If !lTravou
        RespErro(Self, 400, "Servico ocupado com outro envio da filial " + cFilDes + ", tente novamente")
        FreeObj(oJson)
        Return .T.
    EndIf

    // Recusa a mesma nota aguardando/gerada, senao gera o proximo NF-999999. aNum = {cNumCtrl, cErro}
    aNum     := BuscaNum(cFilDes, cCgc, cDoc, cSerie)
    cNumCtrl := aNum[1]
    cErro    := aNum[2]
    If Empty(cErro)
        // cForn/cLoja voltam do JSON ou, se nao informados, da SA2 pelo CNPJ
        cErro := ValidaNota(oJson, @cForn, @cLoja)
        // Todo documento recebido fica na tabela, inclusive o recusado (status 4).
        // A nota nao e gerada aqui: a U_CICOMW02 processa a ZE7 separadamente
        aRet := GrvNota(oJson, cFilDes, cNumCtrl, cErro, cForn, cLoja)
        If aRet[1] == 201 .And. !Empty(cErro)
            aRet := {400, cErro}
        EndIf
    Else
        aRet := {400, cErro}
    EndIf

    UnLockByName(cTrava, .T., .F.)

    ConOut("[PRENOTA] " + cNumCtrl + " -> " + cValToChar(aRet[1]) + " " + aRet[2])

    If aRet[1] == 201
        RespOk(Self, cNumCtrl)
    Else
        RespErro(Self, aRet[1], aRet[2])
    EndIf

    FreeObj(oJson)
Return .T.

/***********************************************************************
Autor: Otavio Barreiro
Data: 22/12/2026
Tipo: Integracao
Rotina: Compras
Funcao: BuscaNum
Info: Define o numctrl do envio. Mesma nota (CNPJ + numero + serie) aguardando ou gerada na ZE7:
      recusa. Senao gera o proximo NF-999999 da filial, inclusive no reenvio de nota com erro ou
      recusa, que fica guardada como historico. Chamar com a trava da filial. Retorna {cNumCtrl, cErro}
************************************************************************/
Static Function BuscaNum(cFilDes, cCgc, cDoc, cSerie)
    Local aArea     := GetArea()
    Local cFilZE7   := xFilial("ZE7", cFilDes)
    Local cAliasQry := GetNextAlias()
    Local cQuery    := ""
    Local aRet      := {"", ""}
    Local nSeq      := 0

    // Mesma nota na filial aguardando (1) ou gerada (2). Erro (3) e recusa (4) nao bloqueiam e
    // nao sao alterados. Campos completados no tamanho, para comparar em qualquer banco
    cQuery := " SELECT ZE7_NUMCTR, ZE7_STATUS FROM " + RetSqlName("ZE7")
    cQuery += "  WHERE ZE7_FILIAL = '" + cFilZE7 + "' "
    cQuery += "    AND ZE7_CGC    = '" + PadR(cCgc, TamSX3("ZE7_CGC")[1]) + "' "
    cQuery += "    AND ZE7_DOC    = '" + PadR(StrTran(cDoc, "'", ""), TamSX3("ZE7_DOC")[1]) + "' "
    cQuery += "    AND ZE7_SERIE  = '" + PadR(StrTran(cSerie, "'", ""), TamSX3("ZE7_SERIE")[1]) + "' "
    cQuery += "    AND ZE7_STATUS IN ('1', '2') "
    cQuery += "    AND D_E_L_E_T_ = ' ' "
    cQuery += "  ORDER BY R_E_C_N_O_ DESC "
    DbUseArea(.T., "TOPCONN", TcGenQry(,, cQuery), cAliasQry, .F., .T.)

    If (cAliasQry)->(!Eof())
        If (cAliasQry)->ZE7_STATUS == "2"
            aRet[2] := "Documento ja recebido e gerado no Protheus, numero de controle: " + AllTrim((cAliasQry)->ZE7_NUMCTR)
        Else
            aRet[2] := "Documento ja recebido e aguardando processamento, numero de controle: " + AllTrim((cAliasQry)->ZE7_NUMCTR)
        EndIf
    EndIf
    (cAliasQry)->(DbCloseArea())

    // Todo envio aceito ganha o proximo numero da filial (inclui registros excluidos, para nunca repetir)
    If Empty(aRet[2])
        cQuery := " SELECT MAX(ZE7_NUMCTR) AS MAXNUM FROM " + RetSqlName("ZE7")
        cQuery += "  WHERE ZE7_FILIAL = '" + cFilZE7 + "' "
        cQuery += "    AND ZE7_NUMCTR LIKE 'NF-%' "
        DbUseArea(.T., "TOPCONN", TcGenQry(,, cQuery), cAliasQry, .F., .T.)
        If (cAliasQry)->(!Eof()) .And. ValType((cAliasQry)->MAXNUM) == "C"
            nSeq := Val(SubStr(AllTrim((cAliasQry)->MAXNUM), 4))
        EndIf
        (cAliasQry)->(DbCloseArea())

        aRet[1] := "NF-" + StrZero(nSeq + 1, 6)
    EndIf

    RestArea(aArea)
Return aRet

/***********************************************************************
Autor: Otavio Barreiro
Data: 21/12/2026
Tipo: Integracao
Rotina: Compras
Funcao: ValidaNota
Info: Valida cabecalho e itens antes de gravar. Retorna o motivo da recusa ou vazio.
      Devolve em cForn/cLoja (por referencia) o fornecedor do JSON ou o localizado pelo CNPJ
************************************************************************/
Static Function ValidaNota(oJson, cForn, cLoja)
    Local aArea   := GetArea()
    Local cErro   := ""
    Local oForn   := JsObj(oJson, "fornecedor")
    Local oDoc    := JsObj(oJson, "documento")
    Local aItens  := oJson["itens"]
    Local cFilDes := AllTrim(JsVal(oJson, "filial"))
    Local cCgc    := SoAlfaNum(JsVal(oForn, "cpf_cnpj"))
    Local cDoc    := NumDoc(JsVal(oDoc, "numero"))
    Local cSerie  := AllTrim(JsVal(oDoc, "serie"))
    Local cEspec  := AllTrim(JsVal(oDoc, "especie"))
    Local cChave  := AllTrim(JsVal(oDoc, "chave_acesso"))
    Local cCond   := AllTrim(JsVal(oDoc, "condicao_pagamento"))
    Local cNatur  := AllTrim(JsVal(oDoc, "natureza"))
    Local nComTes := 0
    Local lDuplic := .F.
    Local nI      := 0

    cForn := AllTrim(JsVal(oForn, "codigo"))
    cLoja := AllTrim(JsVal(oForn, "loja"))

    // Filial ja validada no metodo POST
    Do Case
        Case Empty(cCgc)
            cErro := "Campo obrigatorio nao informado: fornecedor.cpf_cnpj"
        Case Empty(cDoc)
            cErro := "Campo obrigatorio nao informado: documento.numero"
        Case Len(cDoc) > TamSX3("F1_DOC")[1]
            cErro := "Campo documento.numero maior que o permitido: " + cDoc
        Case Len(cSerie) > TamSX3("F1_SERIE")[1]
            cErro := "Campo documento.serie maior que o permitido: " + cSerie
        Case Empty(cEspec)
            cErro := "Campo obrigatorio nao informado: documento.especie"
        Case Len(cEspec) > TamSX3("F1_ESPECIE")[1]
            cErro := "Campo documento.especie maior que o permitido: " + cEspec
        Case Empty(DataBr(JsVal(oDoc, "emissao")))
            cErro := "Campo documento.emissao invalido (esperado DD/MM/AAAA)"
        Case DataBr(JsVal(oDoc, "emissao")) > Date()
            cErro := "Campo documento.emissao maior que a data atual"
        Case !Empty(cChave) .And. Len(cChave) <> 44
            cErro := "Campo documento.chave_acesso deve ter 44 caracteres"
        Case JsVal(oDoc, "frete", "N") < 0 .Or. JsVal(oDoc, "seguro", "N") < 0 .Or. JsVal(oDoc, "despesa", "N") < 0
            cErro := "Campos documento.frete, seguro e despesa nao podem ser negativos"
        Case ValType(aItens) <> "A" .Or. Len(aItens) == 0
            cErro := "Campo obrigatorio nao informado: itens"
    EndCase

    // Cadastros sao consultados na filial de destino do documento.
    // Codigo ou loja nao informados: localiza o fornecedor na SA2 pelo CNPJ antes de gravar
    If Empty(cErro) .And. (Empty(cForn) .Or. Empty(cLoja))
        cErro := FornCgc(cFilDes, cCgc, @cForn, @cLoja)
    EndIf

    If Empty(cErro)
        SA2->(DbSetOrder(1)) // A2_FILIAL+A2_COD+A2_LOJA
        SF1->(DbSetOrder(1)) // F1_FILIAL+F1_DOC+F1_SERIE+F1_FORNECE+F1_LOJA+F1_TIPO
        If Len(cForn) > TamSX3("A2_COD")[1] .Or. Len(cLoja) > TamSX3("A2_LOJA")[1] .Or. ;
           !SA2->(DbSeek(xFilial("SA2", cFilDes) + PadR(cForn, TamSX3("A2_COD")[1]) + PadR(cLoja, TamSX3("A2_LOJA")[1])))
            cErro := "Fornecedor nao encontrado no Protheus: " + cForn + "/" + cLoja
        ElseIf SA2->A2_MSBLQL == "1"
            cErro := "Fornecedor bloqueado no Protheus: " + cForn + "/" + cLoja
        ElseIf SoAlfaNum(SA2->A2_CGC) <> cCgc
            // Codigo/loja informados devem pertencer ao CNPJ enviado
            cErro := "CNPJ " + cCgc + " diferente do cadastro do fornecedor " + cForn + "/" + cLoja
        ElseIf SF1->(DbSeek(xFilial("SF1", cFilDes) + PadR(cDoc, TamSX3("F1_DOC")[1]) + PadR(cSerie, TamSX3("F1_SERIE")[1]) + ;
               PadR(cForn, TamSX3("F1_FORNECE")[1]) + PadR(cLoja, TamSX3("F1_LOJA")[1]) + "N"))
            cErro := "Documento de entrada ja existe no Protheus: " + cDoc + "/" + cSerie
        EndIf
    EndIf

    If Empty(cErro)
        If !Empty(cCond) .And. !AchaCad("SE4", cFilDes, cCond, "E4_CODIGO")
            cErro := "Condicao de pagamento nao encontrada no Protheus: " + cCond
        ElseIf !Empty(cNatur) .And. !AchaCad("SED", cFilDes, cNatur, "ED_CODIGO")
            cErro := "Natureza nao encontrada no Protheus: " + cNatur
        EndIf
    EndIf

    If Empty(cErro)
        For nI := 1 To Len(aItens)
            cErro := ValidaItem(aItens[nI], cFilDes, @nComTes, @lDuplic)
            If !Empty(cErro)
                cErro := "Item " + cValToChar(nI) + ": " + cErro
                Exit
            EndIf
        Next nI
    EndIf

    If Empty(cErro)
        // Documento parcialmente classificado nao existe no Protheus
        If nComTes > 0 .And. nComTes < Len(aItens)
            cErro := "Informe a TES em todos os itens (documento classificado) ou em nenhum (pre-nota)"
        ElseIf lDuplic .And. Empty(cCond)
            cErro := "Campo documento.condicao_pagamento obrigatorio quando a TES gera duplicata"
        EndIf
    EndIf

    RestArea(aArea)
Return cErro

/***********************************************************************
Autor: Otavio Barreiro
Data: 22/12/2026
Tipo: Integracao
Rotina: Compras
Funcao: FornCgc
Info: Localiza o fornecedor ativo pelo CNPJ, respeitando codigo ou loja se um deles vier no JSON.
      Devolve cForn/cLoja por referencia. Retorna o motivo da recusa ou vazio
************************************************************************/
Static Function FornCgc(cFilDes, cCgc, cForn, cLoja)
    Local cFilSA2 := xFilial("SA2", cFilDes)
    Local nTamCgc := TamSX3("A2_CGC")[1]
    Local aAchou  := {}
    Local lBloq   := .F.

    If Len(cCgc) > nTamCgc
        Return "Fornecedor nao encontrado no Protheus para o CNPJ: " + cCgc
    EndIf

    SA2->(DbSetOrder(3)) // A2_FILIAL+A2_CGC
    SA2->(DbSeek(cFilSA2 + PadR(cCgc, nTamCgc)))
    While SA2->(!Eof()) .And. SA2->A2_FILIAL == cFilSA2 .And. AllTrim(SA2->A2_CGC) == cCgc
        If (Empty(cForn) .Or. AllTrim(SA2->A2_COD) == cForn) .And. (Empty(cLoja) .Or. AllTrim(SA2->A2_LOJA) == cLoja)
            If SA2->A2_MSBLQL == "1"
                lBloq := .T.
            Else
                aAdd(aAchou, {AllTrim(SA2->A2_COD), AllTrim(SA2->A2_LOJA)})
            EndIf
        EndIf
        SA2->(DbSkip())
    EndDo

    Do Case
        Case Len(aAchou) == 0 .And. lBloq
            Return "Fornecedor bloqueado no Protheus para o CNPJ: " + cCgc
        Case Len(aAchou) == 0
            Return "Fornecedor nao encontrado no Protheus para o CNPJ: " + cCgc
        Case Len(aAchou) > 1
            // Mais de uma loja ativa com o mesmo CNPJ: nao escolhe por conta propria
            Return "Mais de um fornecedor ativo com o CNPJ " + cCgc + ": informe fornecedor.codigo e fornecedor.loja"
    EndCase

    cForn := aAchou[1][1]
    cLoja := aAchou[1][2]
Return ""

/***********************************************************************
Autor: Otavio Barreiro
Data: 22/12/2026
Tipo: Integracao
Rotina: Compras
Funcao: SoAlfaNum
Info: Remove mascara de CPF/CNPJ mantendo digitos e letras maiusculas (CNPJ alfanumerico)
************************************************************************/
Static Function SoAlfaNum(cTexto)
    Local cRet := ""
    Local cCar := ""
    Local nI   := 0

    cTexto := Upper(AllTrim(cTexto))
    For nI := 1 To Len(cTexto)
        cCar := SubStr(cTexto, nI, 1)
        If IsDigit(cCar) .Or. (cCar >= "A" .And. cCar <= "Z")
            cRet += cCar
        EndIf
    Next nI
Return cRet

/***********************************************************************
Autor: Otavio Barreiro
Data: 21/12/2026
Tipo: Integracao
Rotina: Compras
Funcao: ValidaItem
Info: Valida um item. Soma em nComTes os itens com TES e liga lDuplic se a TES gerar duplicata
************************************************************************/
Static Function ValidaItem(oItem, cFilDes, nComTes, lDuplic)
    Local cErro   := ""
    Local cProd   := AllTrim(JsVal(oItem, "produto"))
    Local cTes    := AllTrim(JsVal(oItem, "tes"))
    Local cCCusto := AllTrim(JsVal(oItem, "centro_custo"))
    Local cPedido := AllTrim(JsVal(oItem, "pedido"))
    Local cItemPc := AllTrim(JsVal(oItem, "item_pedido"))
    Local cValLot := AllTrim(JsVal(oItem, "validade_lote"))

    If ValType(oItem) <> "J"
        Return "formato invalido (esperado objeto)"
    EndIf

    Do Case
        Case Empty(cProd)
            cErro := "campo obrigatorio nao informado: produto"
        Case !AchaCad("SB1", cFilDes, cProd, "B1_COD")
            cErro := "produto nao encontrado no Protheus: " + cProd
        Case SB1->B1_MSBLQL == "1"
            cErro := "produto bloqueado no Protheus: " + cProd
        Case JsVal(oItem, "quantidade", "N") <= 0
            cErro := "campo quantidade deve ser maior que zero"
        Case JsVal(oItem, "valor_unitario", "N") <= 0
            cErro := "campo valor_unitario deve ser maior que zero"
        Case JsVal(oItem, "valor_total", "N") < 0 .Or. JsVal(oItem, "valor_desconto", "N") < 0
            cErro := "campos valor_total e valor_desconto nao podem ser negativos"
        Case Empty(cPedido) <> Empty(cItemPc)
            cErro := "informe pedido e item_pedido juntos"
        Case !Empty(cCCusto) .And. !AchaCad("CTT", cFilDes, cCCusto, "CTT_CUSTO")
            cErro := "centro de custo nao encontrado no Protheus: " + cCCusto
        Case !Empty(cValLot) .And. Empty(DataBr(cValLot))
            cErro := "campo validade_lote invalido (esperado DD/MM/AAAA)"
        Case !Empty(cTes) .And. !AchaCad("SF4", cFilDes, cTes, "F4_CODIGO")
            cErro := "TES nao encontrada no Protheus: " + cTes
        Case !Empty(cTes) .And. SF4->F4_TIPO <> "E"
            cErro := "TES nao e de entrada: " + cTes
        Case !Empty(cTes) .And. SF4->F4_MSBLQL == "1"
            cErro := "TES bloqueada no Protheus: " + cTes
    EndCase

    If Empty(cErro) .And. !Empty(cTes)
        nComTes++
        If SF4->F4_DUPLIC == "S"
            lDuplic := .T.
        EndIf
    EndIf
Return cErro

/***********************************************************************
Autor: Otavio Barreiro
Data: 21/12/2026
Tipo: Integracao
Rotina: Compras
Funcao: AchaCad
Info: Posiciona o cadastro pelo codigo (ordem 1) na filial de destino. Codigo maior que o campo nao e truncado
************************************************************************/
Static Function AchaCad(cAliasCad, cFilDes, cCod, cCampo)
    Local nTam := TamSX3(cCampo)[1]

    If Len(cCod) > nTam
        Return .F.
    EndIf

    (cAliasCad)->(DbSetOrder(1)) // FILIAL+CODIGO
Return (cAliasCad)->(DbSeek(xFilial(cAliasCad, cFilDes) + PadR(cCod, nTam)))

/***********************************************************************
Autor: Otavio Barreiro
Data: 21/12/2026
Tipo: Integracao
Rotina: Compras
Funcao: GrvNota
Info: Grava ZE7/ZE8 (exclusivas) na filial do documento. cRecusa preenchido = grava como recusado.
      Retorna {nCodHttp, cMensagem}
************************************************************************/
Static Function GrvNota(oJson, cFilDes, cNumCtrl, cRecusa, cForn, cLoja)
    Local aArea    := GetArea()
    Local aRet     := {201, "Documento gravado com sucesso"}
    Local cChave   := PadR(cNumCtrl, TamSX3("ZE7_NUMCTR")[1])
    Local cFilZE7  := xFilial("ZE7", cFilDes)
    Local cFilZE8  := xFilial("ZE8", cFilDes)
    Local oForn    := JsObj(oJson, "fornecedor")
    Local oDoc     := JsObj(oJson, "documento")
    Local aItens   := oJson["itens"]
    Local oItem    := Nil
    Local nI       := 0
    Local nTotal   := 0
    Local lFalha   := .F.
    Local cErroExe := ""
    Local bErroAnt := Nil

    If ValType(aItens) <> "A"
        aItens := {}
    EndIf

    bErroAnt := ErrorBlock({|oErr| cErroExe := oErr:Description, Break(oErr)})

    // O Begin Sequence fica dentro da transacao para o Recover sempre ser acionado
    Begin Transaction
        Begin Sequence

            DbSelectArea("ZE8")
            DbSelectArea("ZE7")

            // Sempre inclui: o numctrl e novo a cada envio, registros anteriores ficam como historico
            RecLock("ZE7", .T.)
                ZE7->ZE7_FILIAL := cFilZE7
                ZE7->ZE7_NUMCTR := cChave
                ZE7->ZE7_FILDES := JsVal(oJson, "filial")
                ZE7->ZE7_CGC    := SoAlfaNum(JsVal(oForn, "cpf_cnpj"))
                // Fornecedor do JSON ou localizado na SA2 pelo CNPJ
                ZE7->ZE7_FORNEC := cForn
                ZE7->ZE7_LOJA   := cLoja
                ZE7->ZE7_DOC    := NumDoc(JsVal(oDoc, "numero"))
                ZE7->ZE7_SERIE  := JsVal(oDoc, "serie")
                ZE7->ZE7_ESPECI := JsVal(oDoc, "especie")
                ZE7->ZE7_EMISSA := DataBr(JsVal(oDoc, "emissao"))
                ZE7->ZE7_CHVNFE := JsVal(oDoc, "chave_acesso")
                ZE7->ZE7_CONDPG := JsVal(oDoc, "condicao_pagamento")
                ZE7->ZE7_NATURE := JsVal(oDoc, "natureza")
                ZE7->ZE7_FRETE  := JsVal(oDoc, "frete", "N")
                ZE7->ZE7_SEGURO := JsVal(oDoc, "seguro", "N")
                ZE7->ZE7_DESPES := JsVal(oDoc, "despesa", "N")
                // Controle do processamento
                ZE7->ZE7_CLASSI := "N"
                ZE7->ZE7_STATUS := IIf(Empty(cRecusa), "1", "4") // 1=Recebido 2=Processado 3=Erro 4=Recusado
                // Campo caractere: grava ate o tamanho dele
                ZE7->ZE7_MSGERR := SubStr(cRecusa, 1, TamSX3("ZE7_MSGERR")[1])
                ZE7->ZE7_DTINC  := Date()
                ZE7->ZE7_HRINC  := Time()
                ZE7->ZE7_DTPROC := CToD("")
                ZE7->ZE7_HRPROC := ""
            ZE7->(MsUnlock())

            For nI := 1 To Len(aItens)
                oItem := aItens[nI]
                If ValType(oItem) <> "J"
                    Loop
                EndIf

                // Total nao informado: calcula pela quantidade x unitario
                nTotal := JsVal(oItem, "valor_total", "N")
                If nTotal == 0
                    nTotal := Round(JsVal(oItem, "quantidade", "N") * JsVal(oItem, "valor_unitario", "N"), TamSX3("D1_TOTAL")[2])
                EndIf

                RecLock("ZE8", .T.)
                    ZE8->ZE8_FILIAL := cFilZE8
                    ZE8->ZE8_NUMCTR := cChave
                    ZE8->ZE8_ITEM   := StrZero(nI, TamSX3("ZE8_ITEM")[1])
                    ZE8->ZE8_PRODUT := JsVal(oItem, "produto")
                    ZE8->ZE8_QUANT  := JsVal(oItem, "quantidade", "N")
                    ZE8->ZE8_VUNIT  := JsVal(oItem, "valor_unitario", "N")
                    ZE8->ZE8_TOTAL  := nTotal
                    ZE8->ZE8_VLDESC := JsVal(oItem, "valor_desconto", "N")
                    ZE8->ZE8_TES    := JsVal(oItem, "tes")
                    ZE8->ZE8_LOCAL  := JsVal(oItem, "armazem")
                    ZE8->ZE8_PEDIDO := JsVal(oItem, "pedido")
                    ZE8->ZE8_ITEMPC := JsVal(oItem, "item_pedido")
                    ZE8->ZE8_CCUSTO := JsVal(oItem, "centro_custo")
                    ZE8->ZE8_CONTA  := JsVal(oItem, "conta_contabil")
                    ZE8->ZE8_LOTE   := JsVal(oItem, "lote")
                    ZE8->ZE8_DTVALI := DataBr(JsVal(oItem, "validade_lote"))
                ZE8->(MsUnlock())
            Next nI

        Recover
            lFalha := .T.
        End Sequence

        If lFalha
            DisarmTransaction()
        EndIf
    End Transaction

    ErrorBlock(bErroAnt)

    If lFalha
        MsUnlockAll()
        aRet := {500, "Falha ao gravar documento: " + cErroExe}
    EndIf

    RestArea(aArea)
Return aRet

/***********************************************************************
Autor: Otavio Barreiro
Data: 21/12/2026
Tipo: Integracao
Rotina: Compras
Funcao: NumDoc
Info: Numero do documento com zeros a esquerda no tamanho do F1_DOC quando for so digitos
************************************************************************/
Static Function NumDoc(cNumero)
    Local cRet := AllTrim(cNumero)
    Local nTam := TamSX3("F1_DOC")[1]
    Local nI   := 0

    If Empty(cRet) .Or. Len(cRet) >= nTam
        Return cRet
    EndIf

    For nI := 1 To Len(cRet)
        If !IsDigit(SubStr(cRet, nI, 1))
            Return cRet
        EndIf
    Next nI
Return PadL(cRet, nTam, "0")

/***********************************************************************
Autor: Otavio Barreiro
Data: 21/12/2026
Tipo: Integracao
Rotina: Compras
Funcao: RespOk
Info: Resposta de sucesso: documento gravado na ZE7/ZE8, aguardando a geracao pela CICOMW02
************************************************************************/
Static Function RespOk(oRest, cNumCtrl)
    Local oResp := JsonObject():New()

    oResp["Codigo"]   := "201"
    oResp["Mensagem"] := "Documento recebido com sucesso, numero de controle: " + cNumCtrl
    oResp["numctrl"]  := cNumCtrl
    oRest:SetStatus(201)
    oRest:SetResponse(EncodeUTF8(oResp:ToJson()))
    FreeObj(oResp)
Return Nil

/***********************************************************************
Autor: Otavio Barreiro
Data: 21/12/2026
Tipo: Integracao
Rotina: Compras
Funcao: RespErro
Info: Resposta de erro com errorCode/errorMessage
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
Data: 21/12/2026
Tipo: Integracao
Rotina: Compras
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
Data: 21/12/2026
Tipo: Integracao
Rotina: Compras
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
        // Sem espacos nas pontas, para gravar igual ao que foi validado
        xVal := AllTrim(xVal)
    EndIf
Return xVal

/***********************************************************************
Autor: Otavio Barreiro
Data: 21/12/2026
Tipo: Integracao
Rotina: Compras
Funcao: DataBr
Info: Converte "DD/MM/AAAA" em data, sem depender do SET DATE. Invalida retorna vazia
************************************************************************/
Static Function DataBr(cTexto)
    Local dData := CToD("")

    cTexto := AllTrim(cTexto)
    If Len(cTexto) == 10 .And. SubStr(cTexto, 3, 1) == "/" .And. SubStr(cTexto, 6, 1) == "/"
        dData := SToD(SubStr(cTexto, 7, 4) + SubStr(cTexto, 4, 2) + SubStr(cTexto, 1, 2))
    EndIf
Return dData
