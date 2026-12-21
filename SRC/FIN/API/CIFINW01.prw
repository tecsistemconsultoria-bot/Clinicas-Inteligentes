#Include "TOTVS.ch"
#Include "RESTFUL.ch"
#Include "TopConn.ch"

/*/{Protheus.doc} CIFINW01
API REST de consulta de titulos a pagar (SE2) - Clinicas Inteligentes

Endpoint: GET /rest/TITULOSPAGAR

Parametros (todos opcionais, via query string):
  filialDe       - Filial inicial
  filialAte      - Filial final
  emissaoDe      - Data de emissao inicial   (AAAA-MM-DD ou AAAAMMDD)
  emissaoAte     - Data de emissao final     (AAAA-MM-DD ou AAAAMMDD)
  vencimentoDe   - Data de vencimento real inicial
  vencimentoAte  - Data de vencimento real final
  status         - PAGOS | ABERTOS (ou PENDENTES) | VENCIDOS | TODOS (padrao: TODOS)
                   Aceita mais de um separado por virgula. Ex.: status=ABERTOS,VENCIDOS
                   PAGOS    = saldo zerado
                   ABERTOS  = saldo > 0 e vencimento >= hoje (a vencer)
                   VENCIDOS = saldo > 0 e vencimento <  hoje
  page           - Pagina (padrao 1)
  pageSize       - Registros por pagina (padrao 50, maximo 500)

Exemplo:
  /rest/TITULOSPAGAR?filialDe=01&filialAte=05&vencimentoDe=2026-12-01&vencimentoAte=2026-12-31&status=ABERTOS,VENCIDOS&page=1&pageSize=50

@type  User Function
@since 14/12/2026
/*/
User Function CIFINW01()
Return

//-------------------------------------------------------------------
// Definicao do servico
//-------------------------------------------------------------------
WSRESTFUL TITULOSPAGAR DESCRIPTION "Consulta de titulos a pagar (SE2)" FORMAT APPLICATION_JSON

    WSDATA filialDe      AS STRING OPTIONAL
    WSDATA filialAte     AS STRING OPTIONAL
    WSDATA emissaoDe     AS STRING OPTIONAL
    WSDATA emissaoAte    AS STRING OPTIONAL
    WSDATA vencimentoDe  AS STRING OPTIONAL
    WSDATA vencimentoAte AS STRING OPTIONAL
    WSDATA status        AS STRING OPTIONAL
    WSDATA page          AS STRING OPTIONAL
    WSDATA pageSize      AS STRING OPTIONAL

    WSMETHOD GET DESCRIPTION "Lista titulos a pagar com filtros e paginacao" WSSYNTAX "/TITULOSPAGAR"

END WSRESTFUL

//-------------------------------------------------------------------
// Metodo GET
//-------------------------------------------------------------------
WSMETHOD GET WSRECEIVE filialDe, filialAte, emissaoDe, emissaoAte, vencimentoDe, vencimentoAte, status, page, pageSize WSSERVICE TITULOSPAGAR

    Local cEmiDe    := ""
    Local cEmiAte   := ""
    Local cVenDe    := ""
    Local cVenAte   := ""
    Local cStatus   := ""
    Local aStatus   := {}
    Local cFiltSta  := ""
    Local cFilDe    := ""
    Local cFilAte   := ""
    Local nTamSA2   := 0
    Local nPage     := 1
    Local nPageSize := 50
    Local nIni      := 0
    Local nFim      := 0
    Local nTotal    := 0
    Local nX        := 0
    Local cHoje     := DToS(Date())
    Local cQuery    := ""
    Local cAliasQry := GetNextAlias()
    Local cErro     := ""
    Local oResp     := JsonObject():New()
    Local oItem     := Nil
    Local oImp      := Nil
    Local aItens    := {}
    Local cJson     := ""
    Local cJsonUtf  := ""

    Self:SetContentType("application/json")

    //---------------------------------------------------------------
    // 1) Le e valida os parametros
    //---------------------------------------------------------------
    If !LeData(Self:emissaoDe,     "emissaoDe",     @cEmiDe,  @cErro) .Or. ;
       !LeData(Self:emissaoAte,    "emissaoAte",    @cEmiAte, @cErro) .Or. ;
       !LeData(Self:vencimentoDe,  "vencimentoDe",  @cVenDe,  @cErro) .Or. ;
       !LeData(Self:vencimentoAte, "vencimentoAte", @cVenAte, @cErro)
        SetRestFault(400, EncodeUTF8(cErro))
        Return .F.
    EndIf

    // Status: aceita lista separada por virgula, no singular ou plural; PENDENTE(S) = ABERTOS
    // Comparacao sempre exata (==): aScan com string compara por prefixo e deixava passar
    // valores como "PAGO" sem aplicar filtro nenhum
    cStatus := Upper(AllTrim(IIf(ValType(Self:status) == "C", Self:status, "")))
    If Empty(cStatus)
        cStatus := "TODOS"
    EndIf
    aStatus := StrTokArr(StrTran(cStatus, " ", ""), ",")
    For nX := 1 To Len(aStatus)
        Do Case
            Case aStatus[nX] == "TODOS" .Or. aStatus[nX] == "TODO"
                aStatus[nX] := "TODOS"
            Case aStatus[nX] == "PAGOS" .Or. aStatus[nX] == "PAGO"
                aStatus[nX] := "PAGOS"
            Case aStatus[nX] == "ABERTOS" .Or. aStatus[nX] == "ABERTO" .Or. ;
                 aStatus[nX] == "PENDENTES" .Or. aStatus[nX] == "PENDENTE"
                aStatus[nX] := "ABERTOS"
            Case aStatus[nX] == "VENCIDOS" .Or. aStatus[nX] == "VENCIDO"
                aStatus[nX] := "VENCIDOS"
            Otherwise
                SetRestFault(400, "Parametro status invalido. Use: PAGOS, ABERTOS (PENDENTES), VENCIDOS ou TODOS.")
                Return .F.
        EndCase
    Next nX

    If aScan(aStatus, {|x| x == "TODOS"}) == 0
        For nX := 1 To Len(aStatus)
            cFiltSta += IIf(Empty(cFiltSta), "", " OR ")
            Do Case
                Case aStatus[nX] == "PAGOS"
                    cFiltSta += "(SE2.E2_SALDO = 0)"
                Case aStatus[nX] == "ABERTOS"
                    cFiltSta += "(SE2.E2_SALDO > 0 AND SE2.E2_VENCREA >= '" + cHoje + "')"
                Case aStatus[nX] == "VENCIDOS"
                    cFiltSta += "(SE2.E2_SALDO > 0 AND SE2.E2_VENCREA < '" + cHoje + "')"
            EndCase
        Next nX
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

    // Filial De/Ate. Vazio = todas
    If ValType(Self:filialDe) == "C" .And. !Empty(Self:filialDe)
        cFilDe := AllTrim(Self:filialDe)
    EndIf
    If ValType(Self:filialAte) == "C" .And. !Empty(Self:filialAte)
        cFilAte := AllTrim(Self:filialAte)
    EndIf
    If !Empty(cFilDe)
        cFilDe := PadR(cFilDe, FWSizeFilial())
    EndIf
    If !Empty(cFilAte)
        cFilAte := PadR(cFilAte, FWSizeFilial())
    EndIf

    // Quantos caracteres da filial a SA2 usa (0 = SA2 totalmente compartilhada)
    nTamSA2 := Len(AllTrim(xFilial("SA2")))

    // Abre a SE2 para checar a existencia dos campos no dicionario
    DbSelectArea("SE2")

    //---------------------------------------------------------------
    // 2) Monta a query (com paginacao via ROW_NUMBER)
    //---------------------------------------------------------------
    cQuery := " SELECT * FROM ( "
    cQuery += "   SELECT SE2.E2_FILIAL, SE2.E2_FORNECE, SE2.E2_LOJA, "
    cQuery += "          ISNULL(SA2.A2_NOME, SE2.E2_NOMFOR) AS NOMEFOR, "
    cQuery += "          ISNULL(SA2.A2_CGC, ' ') AS CNPJ, "
    cQuery += "          SE2.E2_NUM, SE2.E2_PREFIXO, SE2.E2_PARCELA, SE2.E2_TIPO, "
    cQuery += "          SE2.E2_NATUREZ, SE2.E2_HIST, SE2.E2_EMISSAO, SE2.E2_VENCTO, SE2.E2_VENCREA, SE2.E2_BAIXA, "
    cQuery += "          SE2.E2_VALOR, SE2.E2_SALDO, SE2.E2_JUROS, SE2.E2_MULTA, "
    // Campos complementares: se nao existirem no dicionario retornam vazio/zero
    cQuery += ColSE2({"E2_FILORIG"}, "FILORIG", .F.)
    cQuery += ColSE2({"E2_CCUSTO", "E2_CCD"}, "CCUSTO", .F.)
    cQuery += ColSE2({"E2_ORIGEM"}, "ORIGEM", .F.)
    cQuery += ColSE2({"E2_VENCORI"}, "VENCORI", .F.)
    cQuery += ColSE2({"E2_ACRESC"}, "ACRESC", .T.)
    cQuery += ColSE2({"E2_DECRESC"}, "DECRESC", .T.)
    cQuery += ColSE2({"E2_DESCONT"}, "DESCONT", .T.)
    cQuery += ColSE2({"E2_VALLIQ"}, "VALLIQ", .T.)
    cQuery += ColSE2({"E2_IRRF"}, "IRRF", .T.)
    cQuery += ColSE2({"E2_ISS"}, "ISS", .T.)
    cQuery += ColSE2({"E2_INSS"}, "INSS", .T.)
    cQuery += ColSE2({"E2_PIS", "E2_VRETPIS"}, "PIS", .T.)
    cQuery += ColSE2({"E2_COFINS", "E2_VRETCOF"}, "COFINS", .T.)
    cQuery += ColSE2({"E2_CSLL", "E2_VRETCSL"}, "CSLL", .T.)
    cQuery += ColSE2({"E2_DATAAGE"}, "DATAAGE", .F.)
    cQuery += ColSE2({"E2_NUMBOR"}, "NUMBOR", .F.)
    cQuery += ColSE2({"E2_DTBORDE"}, "DTBORDE", .F.)
    cQuery += ColSE2({"E2_DATALIB"}, "DATALIB", .F.)
    cQuery += ColSE2({"E2_STATLIB"}, "STATLIB", .F.)
    cQuery += ColSE2({"E2_FORMPAG"}, "FORMPAG", .F.)
    cQuery += ColSE2({"E2_FATPREF"}, "FATPREF", .F.)
    cQuery += ColSE2({"E2_FATURA"}, "FATURA", .F.)
    cQuery += ColSE2({"E2_NUMLIQ"}, "NUMLIQ", .F.)
    cQuery += ColSE2({"E2_TITPAI"}, "TITPAI", .F.)
    cQuery += ColSE2({"E2_RATEIO"}, "RATEIO", .F.)
    cQuery += ColSE2({"E2_MULTNAT"}, "MULTNAT", .F.)
    // Data de cancelamento: ultimo estorno de baixa (SE5, tipo ES) do titulo
    cQuery += "          ISNULL((SELECT MAX(SE5.E5_DATA) FROM " + RetSqlName("SE5") + " SE5 "
    cQuery += "                   WHERE SE5.E5_FILIAL  = SE2.E2_FILIAL "
    cQuery += "                     AND SE5.E5_PREFIXO = SE2.E2_PREFIXO "
    cQuery += "                     AND SE5.E5_NUMERO  = SE2.E2_NUM "
    cQuery += "                     AND SE5.E5_PARCELA = SE2.E2_PARCELA "
    cQuery += "                     AND SE5.E5_TIPO    = SE2.E2_TIPO "
    cQuery += "                     AND SE5.E5_CLIFOR  = SE2.E2_FORNECE "
    cQuery += "                     AND SE5.E5_LOJA    = SE2.E2_LOJA "
    cQuery += "                     AND SE5.E5_RECPAG  = 'R' "
    cQuery += "                     AND SE5.E5_TIPODOC = 'ES' "
    cQuery += "                     AND SE5.D_E_L_E_T_ = ' '), ' ') AS DTCANC, "
    cQuery += "          ROW_NUMBER() OVER (ORDER BY SE2.E2_VENCREA, SE2.E2_FILIAL, SE2.E2_FORNECE, SE2.E2_LOJA, "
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

    If !Empty(cFilDe)
        cQuery += "  AND SE2.E2_FILIAL >= '" + cFilDe + "' "
    EndIf
    If !Empty(cFilAte)
        cQuery += "  AND SE2.E2_FILIAL <= '" + cFilAte + "' "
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

    If !Empty(cFiltSta)
        cQuery += "  AND (" + cFiltSta + ") "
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

        // Identificacao
        oItem["filial"]             := AllTrim((cAliasQry)->E2_FILIAL)
        oItem["filialOrigem"]       := AllTrim((cAliasQry)->FILORIG)
        oItem["prefixo"]            := AllTrim((cAliasQry)->E2_PREFIXO)
        oItem["numeroTitulo"]       := AllTrim((cAliasQry)->E2_NUM)
        oItem["parcela"]            := AllTrim((cAliasQry)->E2_PARCELA)
        oItem["tipo"]               := AllTrim((cAliasQry)->E2_TIPO)
        oItem["codigoFornecedor"]   := AllTrim((cAliasQry)->E2_FORNECE)
        oItem["lojaFornecedor"]     := AllTrim((cAliasQry)->E2_LOJA)
        oItem["nomeFornecedor"]     := AllTrim((cAliasQry)->NOMEFOR)
        oItem["cnpj"]               := AllTrim((cAliasQry)->CNPJ)
        oItem["natureza"]           := AllTrim((cAliasQry)->E2_NATUREZ)
        oItem["centroCusto"]        := AllTrim((cAliasQry)->CCUSTO)
        oItem["historico"]          := AllTrim((cAliasQry)->E2_HIST)
        oItem["rotinaOrigem"]       := AllTrim((cAliasQry)->ORIGEM)

        // Datas
        oItem["dataEmissao"]            := FormataData((cAliasQry)->E2_EMISSAO)
        oItem["dataVencimento"]         := FormataData((cAliasQry)->E2_VENCTO)
        oItem["dataVencimentoReal"]     := FormataData((cAliasQry)->E2_VENCREA)
        oItem["dataVencimentoOriginal"] := FormataData((cAliasQry)->VENCORI)
        oItem["dataBaixa"]              := FormataData((cAliasQry)->E2_BAIXA)
        oItem["dataCancelamento"]       := FormataData((cAliasQry)->DTCANC)

        // Valores
        oItem["valor"]              := (cAliasQry)->E2_VALOR
        oItem["saldo"]              := (cAliasQry)->E2_SALDO
        oItem["valorAcrescimo"]     := (cAliasQry)->ACRESC
        oItem["valorDecrescimo"]    := (cAliasQry)->DECRESC
        oItem["valorJuros"]         := (cAliasQry)->E2_JUROS
        oItem["valorMulta"]         := (cAliasQry)->E2_MULTA
        oItem["valorDesconto"]      := (cAliasQry)->DESCONT
        oItem["valorLiquidoBaixa"]  := (cAliasQry)->VALLIQ

        oImp := JsonObject():New()
        oImp["irrf"]   := (cAliasQry)->IRRF
        oImp["iss"]    := (cAliasQry)->ISS
        oImp["inss"]   := (cAliasQry)->INSS
        oImp["pis"]    := (cAliasQry)->PIS
        oImp["cofins"] := (cAliasQry)->COFINS
        oImp["csll"]   := (cAliasQry)->CSLL
        oImp["total"]  := (cAliasQry)->IRRF + (cAliasQry)->ISS + (cAliasQry)->INSS + ;
                          (cAliasQry)->PIS + (cAliasQry)->COFINS + (cAliasQry)->CSLL
        oItem["impostosRetidos"] := oImp

        // Programacao do pagamento
        oItem["dataAgendamento"]    := FormataData((cAliasQry)->DATAAGE)
        oItem["numeroBordero"]      := AllTrim((cAliasQry)->NUMBOR)
        oItem["dataBordero"]        := FormataData((cAliasQry)->DTBORDE)
        oItem["dataLiberacao"]      := FormataData((cAliasQry)->DATALIB)
        oItem["statusLiberacao"]    := AllTrim((cAliasQry)->STATLIB)
        oItem["formaPagamento"]     := AllTrim((cAliasQry)->FORMPAG)

        // Vinculos (evitar contagem em dobro)
        oItem["faturaPrefixo"]      := AllTrim((cAliasQry)->FATPREF)
        oItem["faturaNumero"]       := AllTrim((cAliasQry)->FATURA)
        oItem["numeroLiquidacao"]   := AllTrim((cAliasQry)->NUMLIQ)
        oItem["tituloPai"]          := AllTrim((cAliasQry)->TITPAI)
        oItem["temRateio"]          := (AllTrim((cAliasQry)->RATEIO) $ "S|1")
        oItem["multiplasNaturezas"] := (AllTrim((cAliasQry)->MULTNAT) $ "S|1")

        oItem["status"]             := DefStatus((cAliasQry)->E2_SALDO, (cAliasQry)->E2_VENCREA, cHoje)

        aAdd(aItens, oItem)

        (cAliasQry)->(DbSkip())
    EndDo

    (cAliasQry)->(DbCloseArea())

    oResp["statusFiltro"] := aStatus   // status efetivamente aplicado no filtro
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
/*/{Protheus.doc} ColSE2
Monta a coluna da query com o primeiro campo da lista que existir
na SE2. Se nenhum existir, devolve vazio (ou zero se numerico).
/*/
//-------------------------------------------------------------------
Static Function ColSE2(aCampos, cApelido, lNumerico)

    Local nX := 0

    For nX := 1 To Len(aCampos)
        If SE2->(FieldPos(aCampos[nX])) > 0
            Return "          SE2." + aCampos[nX] + " AS " + cApelido + ", "
        EndIf
    Next nX

Return "          " + IIf(lNumerico, "0", "' '") + " AS " + cApelido + ", "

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

//-------------------------------------------------------------------
/*/{Protheus.doc} DefStatus
Define o status do titulo: PAGO, ABERTO ou VENCIDO
/*/
//-------------------------------------------------------------------
Static Function DefStatus(nSaldo, cVencto, cHoje)

    If nSaldo <= 0
        Return "PAGO"
    ElseIf cVencto < cHoje
        Return "VENCIDO"
    EndIf

Return "ABERTO"
