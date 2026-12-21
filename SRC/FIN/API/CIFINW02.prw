#Include "TOTVS.ch"
#Include "RESTFUL.ch"
#Include "TopConn.ch"

/*/{Protheus.doc} CIFINW02
API REST de consulta das baixas de titulos a pagar (SE5)
Clinicas Inteligentes

Endpoint: GET /rest/TITULOSPAGOS

Retorna uma linha por baixa (movimento da SE5), incluindo as baixas
canceladas e as estornadas, sinalizadas nos campos "cancelada" e "estornada".

Parametros (todos opcionais, via query string):
  pagamentoDe    - Data de pagamento inicial (AAAA-MM-DD ou AAAAMMDD)
  pagamentoAte   - Data de pagamento final
  filial         - Filial a consultar (padrao: todas as filiais)
  page           - Pagina (padrao 1)
  pageSize       - Registros por pagina (padrao 50, maximo 500)

Exemplo:
  /rest/TITULOSPAGOS?pagamentoDe=2026-12-01&pagamentoAte=2026-12-31&page=1&pageSize=50

@type  User Function
@since 14/12/2026
/*/
User Function CIFINW02()
Return

//-------------------------------------------------------------------
// Definicao do servico
//-------------------------------------------------------------------
WSRESTFUL TITULOSPAGOS DESCRIPTION "Consulta de baixas de titulos a pagar (SE5)" FORMAT APPLICATION_JSON

    WSDATA pagamentoDe   AS STRING OPTIONAL
    WSDATA pagamentoAte  AS STRING OPTIONAL
    WSDATA filial        AS STRING OPTIONAL
    WSDATA page          AS STRING OPTIONAL
    WSDATA pageSize      AS STRING OPTIONAL

    WSMETHOD GET DESCRIPTION "Lista as baixas de titulos a pagar" WSSYNTAX "/TITULOSPAGOS"

END WSRESTFUL

//-------------------------------------------------------------------
// Metodo GET
//-------------------------------------------------------------------
WSMETHOD GET WSRECEIVE pagamentoDe, pagamentoAte, filial, page, pageSize WSSERVICE TITULOSPAGOS

    Local cPagDe    := ""
    Local cPagAte   := ""
    Local cFilBusca := ""
    Local nTamSA2   := 0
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
    If !LeData(Self:pagamentoDe,  "pagamentoDe",  @cPagDe,  @cErro) .Or. ;
       !LeData(Self:pagamentoAte, "pagamentoAte", @cPagAte, @cErro)
        SetRestFault(400, EncodeUTF8(cErro))
        Return .F.
    EndIf

    If !Empty(cPagDe) .And. !Empty(cPagAte) .And. cPagDe > cPagAte
        SetRestFault(400, EncodeUTF8("Parametro pagamentoDe maior que pagamentoAte."))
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

    // Filial: se nao vier no parametro, traz TODAS as filiais
    If ValType(Self:filial) == "C" .And. !Empty(Self:filial)
        cFilBusca := PadR(AllTrim(Self:filial), FWSizeFilial())
    EndIf

    // Quantos caracteres da filial a SA2 usa (0 = SA2 totalmente compartilhada)
    nTamSA2 := Len(AllTrim(xFilial("SA2")))

    //---------------------------------------------------------------
    // 2) Monta a query sobre a SE5 (uma linha por baixa, paginada)
    //---------------------------------------------------------------
    cQuery := " SELECT * FROM ( "
    cQuery += "   SELECT SE5.E5_FILIAL, SE5.E5_PREFIXO, SE5.E5_NUMERO, SE5.E5_PARCELA, SE5.E5_TIPO, "
    cQuery += "          SE5.E5_CLIFOR, SE5.E5_LOJA, "
    cQuery += "          ISNULL(SA2.A2_NOME, ' ') AS NOMEFOR, "
    cQuery += "          ISNULL(SA2.A2_CGC, ' ')  AS CNPJ, "
    cQuery += "          SE5.E5_DATA, SE5.E5_DTDISPO, SE5.E5_VALOR, "
    cQuery += "          SE5.E5_VLJUROS, SE5.E5_VLMULTA, SE5.E5_VLDESCO, "
    cQuery += "          SE5.E5_BANCO, SE5.E5_AGENCIA, SE5.E5_CONTA, "
    cQuery += "          SE5.E5_TIPODOC, SE5.E5_MOTBX, SE5.E5_SEQ, SE5.E5_SITUACA, "
    // Estornada = existe movimento de estorno (ES) para a mesma chave/sequencia
    cQuery += "          CASE WHEN EXISTS ( SELECT 1 FROM " + RetSqlName("SE5") + " EST "
    cQuery += "                              WHERE EST.E5_FILIAL  = SE5.E5_FILIAL "
    cQuery += "                                AND EST.E5_PREFIXO = SE5.E5_PREFIXO "
    cQuery += "                                AND EST.E5_NUMERO  = SE5.E5_NUMERO "
    cQuery += "                                AND EST.E5_PARCELA = SE5.E5_PARCELA "
    cQuery += "                                AND EST.E5_TIPO    = SE5.E5_TIPO "
    cQuery += "                                AND EST.E5_CLIFOR  = SE5.E5_CLIFOR "
    cQuery += "                                AND EST.E5_LOJA    = SE5.E5_LOJA "
    cQuery += "                                AND EST.E5_SEQ     = SE5.E5_SEQ "
    cQuery += "                                AND EST.E5_TIPODOC = 'ES' "
    cQuery += "                                AND EST.D_E_L_E_T_ = ' ' ) "
    cQuery += "               THEN 'S' ELSE 'N' END AS ESTORNADA, "
    cQuery += "          ROW_NUMBER() OVER (ORDER BY SE5.E5_DATA, SE5.E5_FILIAL, SE5.E5_CLIFOR, SE5.E5_LOJA, "
    cQuery += "                                      SE5.E5_PREFIXO, SE5.E5_NUMERO, SE5.E5_PARCELA, SE5.E5_TIPO, "
    cQuery += "                                      SE5.E5_SEQ, SE5.R_E_C_N_O_) AS LINHA, "
    cQuery += "          COUNT(*) OVER () AS TOTAL "
    cQuery += "     FROM " + RetSqlName("SE5") + " SE5 "
    cQuery += "     LEFT JOIN " + RetSqlName("SA2") + " SA2 "
    If nTamSA2 == 0
        cQuery += "       ON SA2.A2_FILIAL  = '" + xFilial("SA2") + "' "
    Else
        cQuery += "       ON SA2.A2_FILIAL  = SUBSTRING(SE5.E5_FILIAL, 1, " + cValToChar(nTamSA2) + ") "
    EndIf
    cQuery += "      AND SA2.A2_COD     = SE5.E5_CLIFOR "
    cQuery += "      AND SA2.A2_LOJA    = SE5.E5_LOJA "
    cQuery += "      AND SA2.D_E_L_E_T_ = ' ' "
    cQuery += "    WHERE SE5.D_E_L_E_T_ = ' ' "
    cQuery += "      AND SE5.E5_RECPAG  = 'P' "                         // contas a pagar
    cQuery += "      AND SE5.E5_NUMERO <> ' ' "                         // so movimentos ligados a titulo
    cQuery += "      AND SE5.E5_TIPODOC IN ('VL','BA','V2','CP') "      // baixas (sem linhas de JR/MT/DC/ES)
    cQuery += "      AND SE5.E5_TIPO NOT LIKE '%-' "                    // ignora abatimentos (AB-, IR-, PI-...)

    If !Empty(cFilBusca)
        cQuery += "  AND SE5.E5_FILIAL = '" + xFilial("SE5", cFilBusca) + "' "
    EndIf

    If !Empty(cPagDe)
        cQuery += "  AND SE5.E5_DATA >= '" + cPagDe + "' "
    EndIf
    If !Empty(cPagAte)
        cQuery += "  AND SE5.E5_DATA <= '" + cPagAte + "' "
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
        oItem["filial"]           := AllTrim((cAliasQry)->E5_FILIAL)
        oItem["chaveTitulo"]      := (cAliasQry)->E5_FILIAL + (cAliasQry)->E5_PREFIXO + (cAliasQry)->E5_NUMERO + ;
                                     (cAliasQry)->E5_PARCELA + (cAliasQry)->E5_TIPO + (cAliasQry)->E5_CLIFOR + (cAliasQry)->E5_LOJA
        oItem["prefixo"]          := AllTrim((cAliasQry)->E5_PREFIXO)
        oItem["numeroTitulo"]     := AllTrim((cAliasQry)->E5_NUMERO)
        oItem["parcela"]          := AllTrim((cAliasQry)->E5_PARCELA)
        oItem["tipo"]             := AllTrim((cAliasQry)->E5_TIPO)
        oItem["codigoFornecedor"] := AllTrim((cAliasQry)->E5_CLIFOR)
        oItem["lojaFornecedor"]   := AllTrim((cAliasQry)->E5_LOJA)
        oItem["nomeFornecedor"]   := AllTrim((cAliasQry)->NOMEFOR)
        oItem["cnpj"]             := AllTrim((cAliasQry)->CNPJ)
        oItem["dataPagamento"]    := FormataData((cAliasQry)->E5_DATA)
        oItem["dataDisponivel"]   := FormataData((cAliasQry)->E5_DTDISPO)
        oItem["valorPago"]        := (cAliasQry)->E5_VALOR
        oItem["valorJuros"]       := (cAliasQry)->E5_VLJUROS
        oItem["valorMulta"]       := (cAliasQry)->E5_VLMULTA
        oItem["valorDesconto"]    := (cAliasQry)->E5_VLDESCO
        oItem["banco"]            := AllTrim((cAliasQry)->E5_BANCO)
        oItem["agencia"]          := AllTrim((cAliasQry)->E5_AGENCIA)
        oItem["conta"]            := AllTrim((cAliasQry)->E5_CONTA)
        oItem["tipoDocumento"]    := AllTrim((cAliasQry)->E5_TIPODOC)
        oItem["motivoBaixa"]      := AllTrim((cAliasQry)->E5_MOTBX)
        oItem["sequencia"]        := AllTrim((cAliasQry)->E5_SEQ)
        oItem["situacao"]         := AllTrim((cAliasQry)->E5_SITUACA)
        oItem["cancelada"]        := ((cAliasQry)->E5_SITUACA $ "C|E|X")
        oItem["estornada"]        := ((cAliasQry)->ESTORNADA == "S")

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
Valida uma data recebida no parametro (AAAA-MM-DD ou AAAAMMDD)
e devolve no formato AAAAMMDD em cData (por referencia).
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
