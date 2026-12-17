#Include "TOTVS.ch"
#Include "RESTFUL.ch"
#Include "TopConn.ch"

/*/{Protheus.doc} CIFINW04
API REST de consulta das filiais (SYS_COMPANY) - Clinicas Inteligentes

Endpoint: GET /rest/CIFILIAIS

Le direto da SYS_COMPANY, sem lista fixa: escritorio/administrativo
(quando tiver filial propria) e clinicas novas aparecem automaticamente
assim que forem cadastradas no configurador.

Parametros (todos opcionais, via query string):
  filial    - Codigo da filial (M0_CODFIL)
  estado    - UF da entrega (M0_ESTENT). Ex.: SP
  page      - Pagina (padrao 1)
  pageSize  - Registros por pagina (padrao 50, maximo 500)

Retorno (por filial): grupoEmpresa, codigo, nome, razaoSocial, cnpj,
  cidade, estado e ativa.
  ativa = .F. quando a filial esta excluida na SYS_COMPANY (D_E_L_E_T_ = '*').

Exemplo:
  /rest/CIFILIAIS?estado=SP&page=1&pageSize=50
  /rest/CIFILIAIS?filial=0101

@type  User Function
@since 17/12/2026
/*/
User Function CIFINW04()
Return

//-------------------------------------------------------------------
// Definicao do servico
//-------------------------------------------------------------------
WSRESTFUL CIFILIAIS DESCRIPTION "Consulta de filiais (SYS_COMPANY)" FORMAT APPLICATION_JSON

    WSDATA filial    AS STRING OPTIONAL
    WSDATA estado    AS STRING OPTIONAL
    WSDATA page      AS STRING OPTIONAL
    WSDATA pageSize  AS STRING OPTIONAL

    WSMETHOD GET DESCRIPTION "Lista as filiais com filtros e paginacao" WSSYNTAX "/CIFILIAIS"

END WSRESTFUL

//-------------------------------------------------------------------
// Metodo GET
//-------------------------------------------------------------------
WSMETHOD GET WSRECEIVE filial, estado, page, pageSize WSSERVICE CIFILIAIS

    Local cFilBusca := ""
    Local cUF       := ""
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
    cFilBusca := LeTexto(Self:filial)
    cUF       := Upper(LeTexto(Self:estado))

    If !Empty(cUF) .And. Len(cUF) <> 2
        SetRestFault(400, "Parametro estado invalido. Informe a UF com 2 letras (ex.: SP).")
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
    // Le direto da SYS_COMPANY, inclusive os excluidos (retornam ativa = false)
    cQuery := " SELECT * FROM ( "
    cQuery += "   SELECT SYS_COMPANY.M0_CODIGO, SYS_COMPANY.M0_CODFIL, SYS_COMPANY.M0_FILIAL, "
    cQuery += "          SYS_COMPANY.M0_NOMECOM, SYS_COMPANY.M0_CGC, SYS_COMPANY.M0_CIDENT, "
    cQuery += "          SYS_COMPANY.M0_ESTENT, SYS_COMPANY.D_E_L_E_T_ AS DELETADO, "
    cQuery += "          ROW_NUMBER() OVER (ORDER BY SYS_COMPANY.M0_CODIGO, SYS_COMPANY.M0_CODFIL, "
    cQuery += "                                      SYS_COMPANY.D_E_L_E_T_) AS LINHA, "
    cQuery += "          COUNT(*) OVER () AS TOTAL "
    cQuery += "     FROM SYS_COMPANY "
    cQuery += "    WHERE 1 = 1 "

    If !Empty(cFilBusca)
        cQuery += "  AND RTRIM(SYS_COMPANY.M0_CODFIL) = '" + cFilBusca + "' "
    EndIf
    If !Empty(cUF)
        cQuery += "  AND SYS_COMPANY.M0_ESTENT = '" + cUF + "' "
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
        oItem["grupoEmpresa"] := AllTrim((cAliasQry)->M0_CODIGO)
        oItem["codigo"]       := AllTrim((cAliasQry)->M0_CODFIL)
        oItem["nome"]         := AllTrim((cAliasQry)->M0_FILIAL)
        oItem["razaoSocial"]  := AllTrim((cAliasQry)->M0_NOMECOM)
        oItem["cnpj"]         := AllTrim((cAliasQry)->M0_CGC)
        oItem["cidade"]       := AllTrim((cAliasQry)->M0_CIDENT)
        oItem["estado"]       := AllTrim((cAliasQry)->M0_ESTENT)
        oItem["ativa"]        := Empty((cAliasQry)->DELETADO)   // excluida na SYS_COMPANY = inativa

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
