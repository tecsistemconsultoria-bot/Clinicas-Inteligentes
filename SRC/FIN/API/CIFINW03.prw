#Include "TOTVS.ch"
#Include "RESTFUL.ch"
#Include "TopConn.ch"

/*/{Protheus.doc} CIFINW03
API REST de consulta de naturezas financeiras (SED) - Clinicas Inteligentes

Endpoint: GET /rest/CINATUREZAS

Parametros (todos opcionais, via query string):
  filialDe   - Filial inicial
  filialAte  - Filial final
  codigoDe   - Codigo da natureza inicial
  codigoAte  - Codigo da natureza final
  page       - Pagina (padrao 1)
  pageSize   - Registros por pagina (padrao 50, maximo 500)

Retorno (por natureza): filial, codigo, descricao, tipo, codigoPai, uso,
  condicao (receita/despesa), bloqueado, contaContabil e centro de custo
  (debito/credito). Tipo, uso e condicao trazem tambem a descricao do combo.

Exemplo:
  /rest/CINATUREZAS?filialDe=01&filialAte=01&codigoDe=1000&codigoAte=1999&page=1&pageSize=50

@type  User Function
@since 17/12/2026
/*/
User Function CIFINW03()
Return

//-------------------------------------------------------------------
// Definicao do servico
//-------------------------------------------------------------------
WSRESTFUL CINATUREZAS DESCRIPTION "Consulta de naturezas financeiras (SED)" FORMAT APPLICATION_JSON

    WSDATA filialDe   AS STRING OPTIONAL
    WSDATA filialAte  AS STRING OPTIONAL
    WSDATA codigoDe   AS STRING OPTIONAL
    WSDATA codigoAte  AS STRING OPTIONAL
    WSDATA page       AS STRING OPTIONAL
    WSDATA pageSize   AS STRING OPTIONAL

    WSMETHOD GET DESCRIPTION "Lista naturezas financeiras com filtros e paginacao" WSSYNTAX "/CINATUREZAS"

END WSRESTFUL

//-------------------------------------------------------------------
// Metodo GET
//-------------------------------------------------------------------
WSMETHOD GET WSRECEIVE filialDe, filialAte, codigoDe, codigoAte, page, pageSize WSSERVICE CINATUREZAS

    Local cFilDe    := ""
    Local cFilAte   := ""
    Local cCodDe    := ""
    Local cCodAte   := ""
    Local nPage     := 1
    Local nPageSize := 50
    Local nIni      := 0
    Local nFim      := 0
    Local nTotal    := 0
    Local cQuery    := ""
    Local cAliasQry := GetNextAlias()
    Local oResp     := JsonObject():New()
    Local oItem     := Nil
    Local aItens    := {}
    Local cJson     := ""
    Local cJsonUtf  := ""

    Self:SetContentType("application/json")

    //---------------------------------------------------------------
    // 1) Le os parametros
    //---------------------------------------------------------------
    cFilDe  := LeTexto(Self:filialDe)
    cFilAte := LeTexto(Self:filialAte)
    cCodDe  := LeTexto(Self:codigoDe)
    cCodAte := LeTexto(Self:codigoAte)

    If !Empty(cFilDe) .And. !Empty(cFilAte) .And. cFilDe > cFilAte
        SetRestFault(400, "Parametro filialDe maior que filialAte.")
        Return .F.
    EndIf
    If !Empty(cCodDe) .And. !Empty(cCodAte) .And. cCodDe > cCodAte
        SetRestFault(400, "Parametro codigoDe maior que codigoAte.")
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

    //---------------------------------------------------------------
    // 2) Monta a query (com paginacao via ROW_NUMBER)
    //---------------------------------------------------------------
    // Campos opcionais: se nao existirem no dicionario, retornam em branco
    cQuery := " SELECT * FROM ( "
    cQuery += "   SELECT SED.ED_FILIAL, SED.ED_CODIGO, SED.ED_DESCRIC, "
    cQuery += "          " + CampoSED("ED_TIPO")   + ", "
    cQuery += "          " + CampoSED("ED_PAI")    + ", "
    cQuery += "          " + CampoSED("ED_USO")    + ", "
    cQuery += "          " + CampoSED("ED_COND")   + ", "
    cQuery += "          " + CampoSED("ED_MSBLQL") + ", "
    cQuery += "          " + CampoSED("ED_CONTA")  + ", "
    cQuery += "          " + CampoSED("ED_CCD")    + ", "
    cQuery += "          " + CampoSED("ED_CCC")    + ", "
    cQuery += "          ROW_NUMBER() OVER (ORDER BY SED.ED_FILIAL, SED.ED_CODIGO) AS LINHA, "
    cQuery += "          COUNT(*) OVER () AS TOTAL "
    cQuery += "     FROM " + RetSqlName("SED") + " SED "
    cQuery += "    WHERE SED.D_E_L_E_T_ = ' ' "

    If !Empty(cFilDe)
        cQuery += "  AND SED.ED_FILIAL >= '" + cFilDe + "' "
    EndIf
    If !Empty(cFilAte)
        cQuery += "  AND SED.ED_FILIAL <= '" + cFilAte + "' "
    EndIf
    If !Empty(cCodDe)
        cQuery += "  AND SED.ED_CODIGO >= '" + cCodDe + "' "
    EndIf
    If !Empty(cCodAte)
        cQuery += "  AND SED.ED_CODIGO <= '" + cCodAte + "' "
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
        oItem["filial"]             := AllTrim((cAliasQry)->ED_FILIAL)
        oItem["codigo"]             := AllTrim((cAliasQry)->ED_CODIGO)
        oItem["descricao"]          := AllTrim((cAliasQry)->ED_DESCRIC)
        oItem["tipo"]               := AllTrim((cAliasQry)->ED_TIPO)
        oItem["tipoDescricao"]      := DescCombo("ED_TIPO",   (cAliasQry)->ED_TIPO)
        oItem["codigoPai"]          := AllTrim((cAliasQry)->ED_PAI)
        oItem["uso"]                := AllTrim((cAliasQry)->ED_USO)
        oItem["usoDescricao"]       := DescCombo("ED_USO",    (cAliasQry)->ED_USO)
        oItem["condicao"]           := AllTrim((cAliasQry)->ED_COND)
        oItem["condicaoDescricao"]  := DescCombo("ED_COND",   (cAliasQry)->ED_COND)
        oItem["bloqueado"]          := (AllTrim((cAliasQry)->ED_MSBLQL) == "1")
        oItem["contaContabil"]      := AllTrim((cAliasQry)->ED_CONTA)
        oItem["centroCustoDebito"]  := AllTrim((cAliasQry)->ED_CCD)
        oItem["centroCustoCredito"] := AllTrim((cAliasQry)->ED_CCC)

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

//-------------------------------------------------------------------
/*/{Protheus.doc} LeTexto
Le um parametro texto da query string, sem espacos nas pontas
e sem aspas simples (evita quebra/injecao na query).
/*/
//-------------------------------------------------------------------
Static Function LeTexto(xParam)

    If ValType(xParam) <> "C" .Or. Empty(xParam)
        Return ""
    EndIf

Return StrTran(AllTrim(xParam), "'", "")

//-------------------------------------------------------------------
/*/{Protheus.doc} CampoSED
Devolve o campo para o SELECT. Se o campo nao existir na SED
deste ambiente, devolve branco com o mesmo nome (evita erro na query).
/*/
//-------------------------------------------------------------------
Static Function CampoSED(cCampo)

    DbSelectArea("SED")

    If SED->(FieldPos(cCampo)) > 0
        Return "SED." + cCampo
    EndIf

Return "' ' AS " + cCampo

//-------------------------------------------------------------------
/*/{Protheus.doc} DescCombo
Devolve a descricao da opcao do combo do campo (X3_CBOX).
Ex.: ED_COND "R" -> "Receita". Sem combo, devolve branco.
/*/
//-------------------------------------------------------------------
Static Function DescCombo(cCampo, cValor)

    Local cDesc := ""

    If Empty(cValor)
        Return ""
    EndIf

    cDesc := X3CboxDesc(cCampo, AllTrim(cValor))
    If ValType(cDesc) <> "C"
        cDesc := ""
    EndIf

Return AllTrim(cDesc)
