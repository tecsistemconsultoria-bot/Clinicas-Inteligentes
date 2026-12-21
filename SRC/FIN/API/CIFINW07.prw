#Include "TOTVS.ch"
#Include "RESTFUL.ch"
#Include "TopConn.ch"

/*/{Protheus.doc} CIFINW07
API REST de consulta de borderos (SEA) com os dados do titulo - Clinicas Inteligentes

Endpoint: GET /rest/CIBORDEROS

Tabela principal: SEA. O titulo e localizado conforme a carteira do bordero:
  EA_CART = R (receber) -> SE1
  EA_CART = P (pagar)   -> SE2

Parametros (todos opcionais, via query string):
  filialDe        - Filial de origem inicial (EA_FILORIG)
  filialAte       - Filial de origem final   (EA_FILORIG)
  dataBorderoDe   - Data do bordero inicial  (AAAA-MM-DD ou AAAAMMDD)
  dataBorderoAte  - Data do bordero final    (AAAA-MM-DD ou AAAAMMDD)
  numeroBordero   - Numero do bordero (EA_NUMBOR)
  carteira        - P (pagar) ou R (receber). Vazio = todas
  page            - Pagina (padrao 1)
  pageSize        - Registros por pagina (padrao 50, maximo 500)

Exemplo:
  /rest/CIBORDEROS?dataBorderoDe=2026-11-01&dataBorderoAte=2026-11-30&carteira=P&page=1&pageSize=50

@type  User Function
@since 21/12/2026
/*/
User Function CIFINW07()
Return

//-------------------------------------------------------------------
// Definicao do servico
//-------------------------------------------------------------------
WSRESTFUL CIBORDEROS DESCRIPTION "Consulta de borderos (SEA)" FORMAT APPLICATION_JSON

    WSDATA filialDe       AS STRING OPTIONAL
    WSDATA filialAte      AS STRING OPTIONAL
    WSDATA dataBorderoDe  AS STRING OPTIONAL
    WSDATA dataBorderoAte AS STRING OPTIONAL
    WSDATA numeroBordero  AS STRING OPTIONAL
    WSDATA carteira       AS STRING OPTIONAL
    WSDATA page           AS STRING OPTIONAL
    WSDATA pageSize       AS STRING OPTIONAL

    WSMETHOD GET DESCRIPTION "Lista os titulos em bordero com filtros e paginacao" WSSYNTAX "/CIBORDEROS"

END WSRESTFUL

//-------------------------------------------------------------------
// Metodo GET
//-------------------------------------------------------------------
WSMETHOD GET WSRECEIVE filialDe, filialAte, dataBorderoDe, dataBorderoAte, numeroBordero, carteira, page, pageSize WSSERVICE CIBORDEROS

    Local cFilDe    := ""
    Local cFilAte   := ""
    Local cBorDe    := ""
    Local cBorAte   := ""
    Local cNumBor   := ""
    Local cCart     := ""
    Local cDtBorP   := "' '"
    Local nPage     := 1
    Local nPageSize := 50
    Local nIni      := 0
    Local nFim      := 0
    Local nTotal    := 0
    Local cQuery    := ""
    Local cAliasQry := GetNextAlias()
    Local cErro     := ""
    Local oResp     := JsonObject():New()
    Local oItem     := Nil
    Local aItens    := {}
    Local cJson     := ""
    Local cJsonUtf  := ""

    Self:SetContentType("application/json")

    //---------------------------------------------------------------
    // 1) Le e valida os parametros
    //---------------------------------------------------------------
    If !LeData(Self:dataBorderoDe,  "dataBorderoDe",  @cBorDe,  @cErro) .Or. ;
       !LeData(Self:dataBorderoAte, "dataBorderoAte", @cBorAte, @cErro)
        SetRestFault(400, EncodeUTF8(cErro))
        Return .F.
    EndIf

    cFilDe  := LeTexto(Self:filialDe)
    cFilAte := LeTexto(Self:filialAte)
    cNumBor := LeTexto(Self:numeroBordero)
    cCart   := Upper(LeTexto(Self:carteira))

    If !Empty(cCart) .And. !(cCart == "P" .Or. cCart == "R")
        SetRestFault(400, "Parametro carteira invalido. Use: P (pagar) ou R (receber).")
        Return .F.
    EndIf

    If ValType(Self:page) == "C" .And. !Empty(Self:page)
        nPage := Val(Self:page)
    EndIf
    If ValType(Self:pageSize) == "C" .And. !Empty(Self:pageSize)
        nPageSize := Val(Self:pageSize)
    EndIf
    If nPage < 1
        nPage := 1
    EndIf
    If nPageSize < 1
        nPageSize := 50
    EndIf
    If nPageSize > 500
        nPageSize := 500
    EndIf

    nIni := ((nPage - 1) * nPageSize) + 1
    nFim := nPage * nPageSize

    // Data do bordero na SE2: so usa se o campo existir no dicionario
    DbSelectArea("SE2")
    If SE2->(FieldPos("E2_DTBORDE")) > 0
        cDtBorP := "SE2.E2_DTBORDE"
    EndIf

    //---------------------------------------------------------------
    // 2) Monta a query (com paginacao via ROW_NUMBER)
    //---------------------------------------------------------------
    cQuery := " SELECT * FROM ( "
    cQuery += "   SELECT SEA.EA_FILIAL, SEA.EA_FILORIG, SEA.EA_PREFIXO, SEA.EA_NUM, SEA.EA_PARCELA, "
    cQuery += "          SEA.EA_PORTADO, SEA.EA_AGEDEP, SEA.EA_NUMCON, SEA.EA_NUMBOR, SEA.EA_DATABOR, "
    cQuery += "          SEA.EA_TIPO, SEA.EA_CART, SEA.EA_FORNECE, SEA.EA_LOJA, "
    cQuery += "          SEA.EA_MODELO, SEA.EA_TIPOPAG, SEA.EA_TRANSF, "
    // Dados do titulo: SE1 na carteira a receber, SE2 na carteira a pagar
    cQuery += "          CASE WHEN SEA.EA_CART = 'R' THEN ISNULL(SE1.E1_DATABOR, ' ') ELSE ISNULL(" + cDtBorP + ", ' ') END AS TITBOR, "
    cQuery += "          CASE WHEN SEA.EA_CART = 'R' THEN ISNULL(SE1.E1_VENCTO,  ' ') ELSE ISNULL(SE2.E2_VENCTO,  ' ') END AS VENCTO, "
    cQuery += "          CASE WHEN SEA.EA_CART = 'R' THEN ISNULL(SE1.E1_VENCORI, ' ') ELSE ISNULL(SE2.E2_VENCORI, ' ') END AS VENCORI, "
    cQuery += "          CASE WHEN SEA.EA_CART = 'R' THEN ISNULL(SE1.E1_VALOR, 0) ELSE ISNULL(SE2.E2_VALOR, 0) END AS VALOR, "
    cQuery += "          ROW_NUMBER() OVER (ORDER BY SEA.EA_DATABOR, SEA.EA_NUMBOR, SEA.EA_FILORIG, SEA.EA_PREFIXO, "
    cQuery += "                                      SEA.EA_NUM, SEA.EA_PARCELA, SEA.EA_TIPO, SEA.R_E_C_N_O_) AS LINHA, "
    cQuery += "          COUNT(*) OVER () AS TOTAL "
    cQuery += "     FROM " + RetSqlName("SEA") + " SEA "

    // O vinculo usa a filial de origem, pois a SEA pode ser gravada em outra filial
    cQuery += "     LEFT JOIN " + RetSqlName("SE1") + " SE1 "
    cQuery += "       ON SEA.EA_CART    = 'R' "
    cQuery += "      AND SE1.E1_FILORIG = SEA.EA_FILORIG "
    cQuery += "      AND SE1.E1_PREFIXO = SEA.EA_PREFIXO "
    cQuery += "      AND SE1.E1_NUM     = SEA.EA_NUM "
    cQuery += "      AND SE1.E1_PARCELA = SEA.EA_PARCELA "
    cQuery += "      AND SE1.E1_TIPO    = SEA.EA_TIPO "
    cQuery += "      AND SE1.D_E_L_E_T_ = ' ' "

    cQuery += "     LEFT JOIN " + RetSqlName("SE2") + " SE2 "
    cQuery += "       ON SEA.EA_CART    = 'P' "
    cQuery += "      AND SE2.E2_FILORIG = SEA.EA_FILORIG "
    cQuery += "      AND SE2.E2_PREFIXO = SEA.EA_PREFIXO "
    cQuery += "      AND SE2.E2_NUM     = SEA.EA_NUM "
    cQuery += "      AND SE2.E2_PARCELA = SEA.EA_PARCELA "
    cQuery += "      AND SE2.E2_TIPO    = SEA.EA_TIPO "
    cQuery += "      AND SE2.E2_FORNECE = SEA.EA_FORNECE "
    cQuery += "      AND SE2.E2_LOJA    = SEA.EA_LOJA "
    cQuery += "      AND SE2.D_E_L_E_T_ = ' ' "

    cQuery += "    WHERE SEA.D_E_L_E_T_ = ' ' "
    // So retorna quando o registro da SEA tem o titulo correspondente na SE1 ou SE2
    cQuery += "      AND (SE1.R_E_C_N_O_ IS NOT NULL OR SE2.R_E_C_N_O_ IS NOT NULL) "

    If !Empty(cFilDe)
        cQuery += "  AND SEA.EA_FILORIG >= '" + cFilDe + "' "
    EndIf
    If !Empty(cFilAte)
        cQuery += "  AND SEA.EA_FILORIG <= '" + cFilAte + "' "
    EndIf
    If !Empty(cBorDe)
        cQuery += "  AND SEA.EA_DATABOR >= '" + cBorDe + "' "
    EndIf
    If !Empty(cBorAte)
        cQuery += "  AND SEA.EA_DATABOR <= '" + cBorAte + "' "
    EndIf
    If !Empty(cNumBor)
        cQuery += "  AND SEA.EA_NUMBOR = '" + cNumBor + "' "
    EndIf
    If !Empty(cCart)
        cQuery += "  AND SEA.EA_CART = '" + cCart + "' "
    EndIf

    cQuery += " ) TMP "
    cQuery += " WHERE TMP.LINHA BETWEEN " + cValToChar(nIni) + " AND " + cValToChar(nFim) + " "
    cQuery += " ORDER BY TMP.LINHA "

    DbUseArea(.T., "TOPCONN", TcGenQry(,, cQuery), cAliasQry, .F., .T.)

    //---------------------------------------------------------------
    // 3) Monta o JSON de retorno
    //---------------------------------------------------------------
    While (cAliasQry)->(!Eof())

        nTotal := (cAliasQry)->TOTAL

        oItem := JsonObject():New()

        // Bordero (SEA)
        oItem["filial"]                 := AllTrim((cAliasQry)->EA_FILIAL)
        oItem["filialOrigem"]           := AllTrim((cAliasQry)->EA_FILORIG)
        oItem["prefixo"]                := AllTrim((cAliasQry)->EA_PREFIXO)
        oItem["numeroTitulo"]           := AllTrim((cAliasQry)->EA_NUM)
        oItem["parcela"]                := AllTrim((cAliasQry)->EA_PARCELA)
        oItem["banco"]                  := AllTrim((cAliasQry)->EA_PORTADO)
        oItem["agencia"]                := AllTrim((cAliasQry)->EA_AGEDEP)
        oItem["numeroConta"]            := AllTrim((cAliasQry)->EA_NUMCON)
        oItem["numeroBordero"]          := AllTrim((cAliasQry)->EA_NUMBOR)
        oItem["dataBordero"]            := FormataData((cAliasQry)->EA_DATABOR)
        oItem["tipo"]                   := AllTrim((cAliasQry)->EA_TIPO)
        oItem["carteira"]               := AllTrim((cAliasQry)->EA_CART)
        oItem["codigoFornecedor"]       := AllTrim((cAliasQry)->EA_FORNECE)
        oItem["lojaFornecedor"]         := AllTrim((cAliasQry)->EA_LOJA)
        oItem["modelo"]                 := AllTrim((cAliasQry)->EA_MODELO)
        oItem["tipoPagamento"]          := AllTrim((cAliasQry)->EA_TIPOPAG)
        oItem["transferencia"]          := AllTrim((cAliasQry)->EA_TRANSF)

        // Titulo (SE1 ou SE2, conforme a carteira)
        oItem["dataBorderoTitulo"]      := FormataData((cAliasQry)->TITBOR)
        oItem["dataVencimento"]         := FormataData((cAliasQry)->VENCTO)
        oItem["dataVencimentoOriginal"] := FormataData((cAliasQry)->VENCORI)
        oItem["valor"]                  := (cAliasQry)->VALOR

        aAdd(aItens, oItem)

        (cAliasQry)->(DbSkip())
    EndDo

    (cAliasQry)->(DbCloseArea())

    oResp["page"]     := nPage
    oResp["pageSize"] := nPageSize
    oResp["total"]    := nTotal
    oResp["hasNext"]  := (nTotal > nFim)
    oResp["items"]    := aItens

    cJson    := oResp:ToJson()
    cJsonUtf := EncodeUTF8(cJson)
    If ValType(cJsonUtf) <> "C"
        cJsonUtf := cJson
    EndIf

    Self:SetResponse(cJsonUtf)

    FreeObj(oResp)

Return .T.

/***********************************************************************
Autor: Otavio Barreiro
Data: 21/12/2026
Tipo: Integracao
Rotina: Financeiro
Funcao: LeTexto
Info: Le um parametro texto sem espacos nas pontas e sem aspas simples (evita injecao na query)
************************************************************************/
Static Function LeTexto(xParam)

    If ValType(xParam) <> "C" .Or. Empty(xParam)
        Return ""
    EndIf

Return StrTran(AllTrim(xParam), "'", "")

/***********************************************************************
Autor: Otavio Barreiro
Data: 21/12/2026
Tipo: Integracao
Rotina: Financeiro
Funcao: LeData
Info: Valida a data recebida (AAAA-MM-DD ou AAAAMMDD) e devolve AAAAMMDD em cData por referencia
************************************************************************/
Static Function LeData(xParam, cNome, cData, cErro)

    Local cValor := ""

    cData := ""

    If ValType(xParam) <> "C" .Or. Empty(xParam)
        Return .T.
    EndIf

    cValor := StrTran(AllTrim(xParam), "-", "")

    If Len(cValor) <> 8 .Or. Empty(SToD(cValor))
        cErro := "Parametro " + cNome + " invalido. Use o formato AAAA-MM-DD."
        Return .F.
    EndIf

    cData := cValor

Return .T.

/***********************************************************************
Autor: Otavio Barreiro
Data: 21/12/2026
Tipo: Integracao
Rotina: Financeiro
Funcao: FormataData
Info: Converte AAAAMMDD em AAAA-MM-DD
************************************************************************/
Static Function FormataData(cData)

    If Empty(cData)
        Return ""
    EndIf

Return SubStr(cData, 1, 4) + "-" + SubStr(cData, 5, 2) + "-" + SubStr(cData, 7, 2)
