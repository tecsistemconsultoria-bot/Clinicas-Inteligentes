#Include "TOTVS.ch"
#Include "RESTFUL.ch"
#Include "TopConn.ch"

/*/{Protheus.doc} CIFINW01
API REST de consulta de títulos a pagar (SE2) - Clínicas Inteligentes

Endpoint: GET /rest/TITULOSPAGAR

Parâmetros (todos opcionais, via query string):
  emissaoDe      - Data de emissão inicial   (AAAA-MM-DD ou AAAAMMDD)
  emissaoAte     - Data de emissão final     (AAAA-MM-DD ou AAAAMMDD)
  vencimentoDe   - Data de vencimento inicial
  vencimentoAte  - Data de vencimento final
  status         - PAGOS | ABERTOS | VENCIDOS | TODOS (padrão: TODOS)
                   PAGOS    = saldo zerado
                   ABERTOS  = saldo > 0 e vencimento >= hoje (a vencer)
                   VENCIDOS = saldo > 0 e vencimento <  hoje
  filial         - Filial a consultar (padrão: todas as filiais)
  page           - Página (padrão 1)
  pageSize       - Registros por página (padrão 50, máximo 500)

Exemplo:
  /rest/TITULOSPAGAR?vencimentoDe=2026-12-01&vencimentoAte=2026-12-31&status=ABERTOS&page=1&pageSize=50

@type  User Function
@since 14/12/2026
/*/
User Function CIFINW01()
Return

//-------------------------------------------------------------------
// Definição do serviço
//-------------------------------------------------------------------
WSRESTFUL TITULOSPAGAR DESCRIPTION "Consulta de titulos a pagar (SE2)" FORMAT APPLICATION_JSON

    WSDATA emissaoDe     AS STRING OPTIONAL
    WSDATA emissaoAte    AS STRING OPTIONAL
    WSDATA vencimentoDe  AS STRING OPTIONAL
    WSDATA vencimentoAte AS STRING OPTIONAL
    WSDATA status        AS STRING OPTIONAL
    WSDATA filial        AS STRING OPTIONAL
    WSDATA page          AS STRING OPTIONAL
    WSDATA pageSize      AS STRING OPTIONAL

    WSMETHOD GET DESCRIPTION "Lista titulos a pagar com filtros e paginacao" WSSYNTAX "/TITULOSPAGAR"

END WSRESTFUL

//-------------------------------------------------------------------
// Método GET
//-------------------------------------------------------------------
WSMETHOD GET WSRECEIVE emissaoDe, emissaoAte, vencimentoDe, vencimentoAte, status, filial, page, pageSize WSSERVICE TITULOSPAGAR

    Local cEmiDe    := ""
    Local cEmiAte   := ""
    Local cVenDe    := ""
    Local cVenAte   := ""
    Local cStatus   := ""
    Local cFilBusca := ""
    Local nTamSA2   := 0
    Local nPage     := 1
    Local nPageSize := 50
    Local nIni      := 0
    Local nFim      := 0
    Local nTotal    := 0
    Local cHoje     := DToS(Date())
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
    // 1) Lê e valida os parâmetros
    //---------------------------------------------------------------
    If !LeData(Self:emissaoDe,     "emissaoDe",     @cEmiDe,  @cErro) .Or. ;
       !LeData(Self:emissaoAte,    "emissaoAte",    @cEmiAte, @cErro) .Or. ;
       !LeData(Self:vencimentoDe,  "vencimentoDe",  @cVenDe,  @cErro) .Or. ;
       !LeData(Self:vencimentoAte, "vencimentoAte", @cVenAte, @cErro)
        SetRestFault(400, EncodeUTF8(cErro))
        Return .F.
    EndIf

    cStatus := Upper(AllTrim(IIf(ValType(Self:status) == "C", Self:status, "")))
    If Empty(cStatus)
        cStatus := "TODOS"
    EndIf
    If !(cStatus $ "TODOS|PAGOS|ABERTOS|VENCIDOS")
        SetRestFault(400, "Parametro status invalido. Use: PAGOS, ABERTOS, VENCIDOS ou TODOS.")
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

    // Filial: se não vier no parâmetro, traz TODAS as filiais
    If ValType(Self:filial) == "C" .And. !Empty(Self:filial)
        cFilBusca := PadR(AllTrim(Self:filial), FWSizeFilial())
    EndIf

    // Quantos caracteres da filial a SA2 usa (0 = SA2 totalmente compartilhada)
    nTamSA2 := Len(AllTrim(xFilial("SA2")))

    //---------------------------------------------------------------
    // 2) Monta a query (com paginação via ROW_NUMBER)
    //---------------------------------------------------------------
    cQuery := " SELECT * FROM ( "
    cQuery += "   SELECT SE2.E2_FILIAL, SE2.E2_FORNECE, SE2.E2_LOJA, "
    cQuery += "          ISNULL(SA2.A2_NOME, SE2.E2_NOMFOR) AS NOMEFOR, "
    cQuery += "          ISNULL(SA2.A2_CGC, ' ') AS CNPJ, "
    cQuery += "          SE2.E2_NUM, SE2.E2_PREFIXO, SE2.E2_PARCELA, SE2.E2_TIPO, "
    cQuery += "          SE2.E2_EMISSAO, SE2.E2_VENCREA, "
    cQuery += "          SE2.E2_VALOR, SE2.E2_SALDO, SE2.E2_JUROS, SE2.E2_MULTA, "
    cQuery += "          ROW_NUMBER() OVER (ORDER BY SE2.E2_VENCREA, SE2.E2_FORNECE, SE2.E2_LOJA, "
    cQuery += "                                      SE2.E2_PREFIXO, SE2.E2_NUM, SE2.E2_PARCELA, SE2.E2_TIPO) AS LINHA, "
    cQuery += "          COUNT(*) OVER () AS TOTAL "
    cQuery += "     FROM " + RetSqlName("SE2") + " SE2 "
    cQuery += "     LEFT JOIN " + RetSqlName("SA2") + " SA2 "
    If nTamSA2 == 0
        cQuery += "       ON SA2.A2_FILIAL  = '" + xFilial("SA2") + "' "
    Else
        cQuery += "       ON SA2.A2_FILIAL  = SUBSTRING(SE2.E2_FILIAL, 1, " + cValToChar(nTamSA2) + ") "
    EndIf
    cQuery += "      AND SA2.A2_COD     = SE2.E2_FORNECE "
    cQuery += "      AND SA2.A2_LOJA    = SE2.E2_LOJA "
    cQuery += "      AND SA2.D_E_L_E_T_ = ' ' "
    cQuery += "    WHERE SE2.D_E_L_E_T_ = ' ' "
    cQuery += "      AND SE2.E2_TIPO NOT LIKE '%-' "   // ignora abatimentos (AB-, IR-, PI-...)

    If !Empty(cFilBusca)
        cQuery += "  AND SE2.E2_FILIAL = '" + xFilial("SE2", cFilBusca) + "' "
    EndIf

    If !Empty(cEmiDe)
        cQuery += "  AND SE2.E2_EMISSAO >= '" + cEmiDe + "' "
    EndIf
    If !Empty(cEmiAte)
        cQuery += "  AND SE2.E2_EMISSAO <= '" + cEmiAte + "' "
    EndIf
    If !Empty(cVenDe)
        cQuery += "  AND SE2.E2_VENCREA >= '" + cVenDe + "' "
    EndIf
    If !Empty(cVenAte)
        cQuery += "  AND SE2.E2_VENCREA <= '" + cVenAte + "' "
    EndIf

    Do Case
        Case cStatus == "PAGOS"
            cQuery += "  AND SE2.E2_SALDO = 0 "
        Case cStatus == "ABERTOS"
            cQuery += "  AND SE2.E2_SALDO > 0 AND SE2.E2_VENCREA >= '" + cHoje + "' "
        Case cStatus == "VENCIDOS"
            cQuery += "  AND SE2.E2_SALDO > 0 AND SE2.E2_VENCREA < '" + cHoje + "' "
    EndCase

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
        oItem["filial"]           := AllTrim((cAliasQry)->E2_FILIAL)
        oItem["codigoFornecedor"] := AllTrim((cAliasQry)->E2_FORNECE)
        oItem["lojaFornecedor"]   := AllTrim((cAliasQry)->E2_LOJA)
        oItem["nomeFornecedor"]   := AllTrim((cAliasQry)->NOMEFOR)
        oItem["cnpj"]             := AllTrim((cAliasQry)->CNPJ)
        oItem["numeroTitulo"]     := AllTrim((cAliasQry)->E2_NUM)
        oItem["prefixo"]          := AllTrim((cAliasQry)->E2_PREFIXO)
        oItem["parcela"]          := AllTrim((cAliasQry)->E2_PARCELA)
        oItem["tipo"]             := AllTrim((cAliasQry)->E2_TIPO)
        oItem["dataEmissao"]      := FormataData((cAliasQry)->E2_EMISSAO)
        oItem["dataVencimento"]   := FormataData((cAliasQry)->E2_VENCREA)
        oItem["valor"]            := (cAliasQry)->E2_VALOR
        oItem["saldo"]            := (cAliasQry)->E2_SALDO
        oItem["valorJuros"]       := (cAliasQry)->E2_JUROS
        oItem["valorMulta"]       := (cAliasQry)->E2_MULTA
        oItem["status"]           := DefStatus((cAliasQry)->E2_SALDO, (cAliasQry)->E2_VENCREA, cHoje)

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
/*/{Protheus.doc} LeData
Valida uma data recebida no parâmetro (AAAA-MM-DD ou AAAAMMDD)
e devolve no formato AAAAMMDD em cData (por referência).
/*/
//-------------------------------------------------------------------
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

//-------------------------------------------------------------------
/*/{Protheus.doc} FormataData
Converte AAAAMMDD em AAAA-MM-DD
/*/
//-------------------------------------------------------------------
Static Function FormataData(cData)

    If Empty(cData)
        Return ""
    EndIf

Return SubStr(cData, 1, 4) + "-" + SubStr(cData, 5, 2) + "-" + SubStr(cData, 7, 2)

//-------------------------------------------------------------------
/*/{Protheus.doc} DefStatus
Define o status do título: PAGO, ABERTO ou VENCIDO
/*/
//-------------------------------------------------------------------
Static Function DefStatus(nSaldo, cVencto, cHoje)

    If nSaldo <= 0
        Return "PAGO"
    ElseIf cVencto < cHoje
        Return "VENCIDO"
    EndIf

Return "ABERTO"
