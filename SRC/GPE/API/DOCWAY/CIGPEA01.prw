#include 'protheus.ch'

/*/{Protheus.doc} u_CIGPEA01
Função para obter o token de acesso (Bearer) da API DocWay.
Busca as credenciais (client_id/client_secret) de acordo com a filial informada.
@param cCodfil Caracter - Código da filial Protheus (ex: "003701")
@return cToken Caracter - Retorna o Access Token (ou em branco se falhar)
/*/
User Function CIGPEA01(cCodfil)
    Local cUrl      := "https://service.docway.com.br/stage-auth/connect/token"
    Local cPost     := ""
    Local cResponse := ""
    Local aHeader   := {}
    Local cHeadRet  := ""
    Local cToken    := ""
    Local oJson
    Local cClientId      := ""
    Local cClientSecret  := ""
    Local aCredenciais   := {}
    Local nPos            := 0

    // Credenciais por filial (ambiente STAGE) - Layout: {Filial, ClientId, ClientSecret}
    aAdd(aCredenciais, {"000401", "gcisaovicente"      , "720b6287"}) // GCI SAO VICENTE
    aAdd(aCredenciais, {"000801", "gcitaubate"         , "be7ba28c"}) // GCI TAUBATE
    aAdd(aCredenciais, {"001101", "gcicampolimpo"      , "79fef612"}) // GCI CAMPO LIMPO
    aAdd(aCredenciais, {"001301", "gcisumare"          , "61282749"}) // GCI SUMARE
    aAdd(aCredenciais, {"003301", "gciconsultadopovo"  , "5225a60f"}) // GCI CONSULTA DO POVO
    aAdd(aCredenciais, {"003701", "gcicarapicuiba"     , "df53ce1c"}) // GCI CARAPICUIBA
    aAdd(aCredenciais, {"005101", "gcihortolandia"     , "07e44063"}) // GCI HORTOLANDIA
    aAdd(aCredenciais, {"005601", "gcimarilia"         , "6ef26e5d"}) // GCI MARILIA
    aAdd(aCredenciais, {"007001", "gcimatao"           , "b2184713"}) // GCI MATAO
    aAdd(aCredenciais, {"007101", "gcijardimpaulista"  , "3b7c1597"}) // GCI JARDIM PAULISTA
    aAdd(aCredenciais, {"007401", "gcimongagua"        , "078064ea"}) // GCI MONGAGUA
    aAdd(aCredenciais, {"007601", "gcibiritibamirim"   , "b16ccd41"}) // GCI BIRITIBA MIRIM
    aAdd(aCredenciais, {"023201", "gciubatuba"         , "eee1d19c"}) // GCI UBATUBA
    aAdd(aCredenciais, {"029301", "gcipirassununga"    , "4c5f1557"}) // GCI PIRASSUNUNGA
    aAdd(aCredenciais, {"031201", "gciitapevi"         , "533bed86"}) // GCI ITAPEVI
    aAdd(aCredenciais, {"031401", "gcimongaguaii"      , "8d841be7"}) // GCI MONGAGUA II
    aAdd(aCredenciais, {"034501", "gcispparticipacoes" , "0a0bc0ae"}) // GCI SP PARTICIPACOES
    aAdd(aCredenciais, {"034801", "gciitapetininga"    , "7ae723c4"}) // GCI ITAPETININGA
    aAdd(aCredenciais, {"035001", "gciitatiba"         , "2884bac8"}) // GCI ITATIBA

    // Credenciais por filial (ambiente PRODUCAO) - ainda nao utilizadas.
    // Ao habilitar producao: trocar cUrl acima e descomentar o bloco abaixo.
    // aAdd(aCredenciais, {"000401", "gcisaovicente"      , "97e26e6d"}) // GCI SAO VICENTE
    // aAdd(aCredenciais, {"000801", "gcitaubate"         , "c4fea149"}) // GCI TAUBATE
    // aAdd(aCredenciais, {"001101", "gcicampolimpo"      , "52fa3166"}) // GCI CAMPO LIMPO
    // aAdd(aCredenciais, {"001301", "gcisumare"          , "8a17bb51"}) // GCI SUMARE
    // aAdd(aCredenciais, {"003301", "gciconsultadopovo"  , "48349dd4"}) // GCI CONSULTA DO POVO
    // aAdd(aCredenciais, {"003701", "gcicarapicuiba"     , "89890cda"}) // GCI CARAPICUIBA
    // aAdd(aCredenciais, {"005101", "gcihortolandia"     , "5b8bb9a0"}) // GCI HORTOLANDIA
    // aAdd(aCredenciais, {"005601", "gcimarilia"         , "ab3da27e"}) // GCI MARILIA
    // aAdd(aCredenciais, {"007001", "gcimatao"           , "50f5b1e8"}) // GCI MATAO
    // aAdd(aCredenciais, {"007101", "gcijardimpaulista"  , "fc2b117f"}) // GCI JARDIM PAULISTA
    // aAdd(aCredenciais, {"007401", "gcimongagua"        , "87ef631d"}) // GCI MONGAGUA
    // aAdd(aCredenciais, {"007601", "gcibiritibamirim"   , "c6c21a9b"}) // GCI BIRITIBA MIRIM
    // aAdd(aCredenciais, {"023201", "gciubatuba"         , "055a8cf3"}) // GCI UBATUBA
    // aAdd(aCredenciais, {"029301", "gcipirassununga"    , "f7a5c6ee"}) // GCI PIRASSUNUNGA
    // aAdd(aCredenciais, {"031201", "gciitapevi"         , "3f81dbff"}) // GCI ITAPEVI
    // aAdd(aCredenciais, {"031401", "gcimongaguaii"      , "b6d12f6e"}) // GCI MONGAGUA II
    // aAdd(aCredenciais, {"034501", "gcispparticipacoes" , "ae6f0410"}) // GCI SP PARTICIPACOES
    // aAdd(aCredenciais, {"034801", "gciitapetininga"    , "475be202"}) // GCI ITAPETININGA
    // aAdd(aCredenciais, {"035001", "gciitatiba"         , "962489f3"}) // GCI ITATIBA

    nPos := aScan(aCredenciais, {|x| x[1] == cCodfil})

    If nPos == 0
        ConOut("DocWay API: Filial '" + cCodfil + "' não possui credencial cadastrada. Processo abortado.")
        Return cToken
    EndIf

    cClientId     := aCredenciais[nPos][2]
    cClientSecret := aCredenciais[nPos][3]

    cPost += "grant_type=client_credentials"
    cPost += "&scope=api1"
    cPost += "&client_id=" + cClientId
    cPost += "&client_secret=" + cClientSecret

    aAdd(aHeader, "Content-Type: application/x-www-form-urlencoded")

    cResponse := HttpPost(cUrl, "application/x-www-form-urlencoded", cPost, 120, aHeader, @cHeadRet)

    If !Empty(cResponse)
        
        FWJsonDeserialize(cResponse, @oJson)

        If ValType(oJson) == "O" 
            cToken := oJson:access_token
            ConOut("DocWay API: Token obtido com sucesso para a filial " + cCodfil + ".")
        Else
            ConOut("DocWay API: Falha ao encontrar o token no retorno. Resposta: " + cResponse)
        EndIf
        
    Else
        ConOut("DocWay API: Falha na requisição. Servidor não retornou dados.")
    EndIf

Return cToken
