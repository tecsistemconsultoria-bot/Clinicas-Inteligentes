#include "totvs.ch"
#include "topconn.ch"

/*/{Protheus.doc} CIGPEP09
Replicador Em fila -> Periodos (RCH / GPEA400).
Le os periodos da filial de origem (MV_FILREPL, ex.: 0001 -> 000101) marcados com "Integra? = Sim"
e replica o periodo completo (cabecalho RFQ, roteiros RCH e calendario RCF/RCG) para as demais filiais:
roteiro que falta e incluido; roteiro em aberto e corrigido; roteiro ja fechado no destino nao e
alterado; roteiro fechado na origem nao e copiado. O processo precisa existir no destino.
O periodo so sai da fila se ficou correto em todas as filiais.
ATENCAO: o CIGPEP10 (Nova Filial) chama este fonte com U_CIGPEP09(.T.) (compilar os dois juntos).
@type function
@author Tecsistem
@since 10/12/2026
/*/
User Function CIGPEP09(lNovaFil)
Local cFilOri   := ""
Local aPeriodos := {}
Local cSoGrupo  := ""

Default lNovaFil := .F.

cFilOri := FilOrig()
If lNovaFil
    //Nova Filial: todos os periodos em aberto, so o que falta (chamado pelo CIGPEP10)
    aPeriodos := PerAbert(cFilOri)
    If Len(aPeriodos) == 0
        MsgInfo("A filial "+AllTrim(cFilOri)+" nao tem periodos em aberto para copiar.","Replicador de Periodos")
    ElseIf PedeFil(@cSoGrupo)
        Processa({||ExecRepl(.T.,aPeriodos,cSoGrupo,cFilOri)}, "Aguarde...", "Replicador de Periodos...",.F. )
    EndIf
Else
    aPeriodos := FilaPer(cFilOri)
    If Len(aPeriodos) == 0
        MsgInfo("Nenhum periodo da filial "+AllTrim(cFilOri)+" esta marcado para replicar (campo Integra? = Sim).","Replicador de Periodos")
    ElseIf PedeFil(@cSoGrupo)
        Processa({||ExecRepl(.F.,aPeriodos,cSoGrupo,cFilOri)}, "Aguarde...", "Replicador de Periodos...",.F. )
    EndIf
EndIf
return

/*/{Protheus.doc} FilOrig
Filial de origem dos periodos: MV_FILREPL guarda so o grupo (ex.: 0001) e a tabela de periodos e
exclusiva por filial; usa a menor filial da RCH que comeca com o grupo (ex.: 000101).
@type function
@author Tecsistem
@since 10/12/2026
@return character, filial de origem (RCH_FILIAL)
/*/
Static Function FilOrig()
Local cGrupo := AllTrim(SuperGetMV("MV_FILREPL",.F.,"0001"))
Local cRet   := ""
Local cAlias := GetNextAlias()
Local cQry   := ""

cQry := " SELECT MIN(H.RCH_FILIAL) FILORI "
cQry += " FROM "+RetSQLName('RCH')+" H (NOLOCK) "
cQry += " WHERE H.D_E_L_E_T_ = ' ' "
cQry += " AND H.RCH_FILIAL LIKE '"+cGrupo+"%' "

dbUseArea(.T., "TOPCONN", TcGenQry(,,cQry), cAlias, .F., .T.)
If (cAlias)->(!EOF()) .And. !Empty((cAlias)->FILORI)
    cRet := (cAlias)->FILORI
EndIf
(cAlias)->(dbCloseArea())
If Empty(cRet)
    cRet := xFilial("RCH",cGrupo)
EndIf
return cRet

/*/{Protheus.doc} PedeFil
Pergunta a filial de destino (vazio = todas).
@type function
@author Tecsistem
@since 10/12/2026
@param cSoGrupo, character, por referencia: filial ou inicio da filial informado, ou vazio
@return logical, .F. se cancelou
/*/
Static Function PedeFil(cSoGrupo)
Local aPergs    := {}
Local aResp     := {}
Local cGrupo    := Space(6)
Local lRet      := .F.
Local lContinua := .T.

While lContinua
    aPergs := {{1,"Somente a filial (vazio = todas)",cGrupo,"@!","","","",50,.F.}}
    aResp  := {}
    If ParamBox(aPergs,"Replicador de Periodos",@aResp,,,,,,,,.F.,.F.)
        cGrupo := PadR(AllTrim(cValToChar(aResp[1])),6)
        If !Empty(cGrupo) .And. Len(AllTrim(cGrupo)) < 4
            MsgAlert("Informe ao menos as 4 primeiras posicoes da filial. Exemplo: 0002 ou 000201.","Replicador de Periodos")
        Else
            cSoGrupo  := AllTrim(cGrupo)
            lRet      := .T.
            lContinua := .F.
        EndIf
    Else
        lContinua := .F.
    EndIf
EndDo
return lRet

/*/{Protheus.doc} ExecRepl
Replica os periodos e mostra o resumo. Usada pelo Em fila e pelo Nova Filial.
@type function
@author Tecsistem
@since 10/12/2026
@param lSoInclui, logical, .T. = so inclui roteiros que faltam (Nova Filial); .F. = inclui e corrige (Em fila)
@param aPeriodos, array, periodos a replicar: {Processo, Periodo, NroPagto}
@param cSoGrupo, character, filial (ou inicio dela) informada; vazio = todas
@param cFilOri, character, filial de origem (RCH_FILIAL)
@return logical, .T. se nao houve problema
/*/
Static Function ExecRepl(lSoInclui,aPeriodos,cSoGrupo,cFilOri)
Local aCampos := CamposRCH()
Local aOrigem := {}
Local aDest   := {}
Local aProb   := {}
Local aRes    := {}
Local aTot    := {0,0,0,0,0,0}
Local nD      := 0
Local nX      := 0
Local cCRLF   := Chr(13)+Chr(10)
Local cMsgFim := ""

IncProc("Lendo os periodos da filial "+AllTrim(cFilOri))
aOrigem := LeOrigem(cFilOri,aPeriodos,aCampos)
aDest   := Destinos(cFilOri,cSoGrupo,lSoInclui)

ProcRegua(Len(aDest))
For nD := 1 to Len(aDest)
    //aDest[nD] = {Filial da RCH no destino, Filial da RCJ no destino}
    IncProc("Filial "+AllTrim(aDest[nD][1])+" ("+cValToChar(nD)+" de "+cValToChar(Len(aDest))+")")
    ProcessMessages()
    aRes := UmDestino(aDest[nD],aOrigem,aCampos,lSoInclui)
    //aRes: {Roteiros incluidos, Roteiros corrigidos, Roteiros fechados no destino, {Motivos}}
    aTot[1] += aRes[1]
    aTot[2] += aRes[2]
    aTot[6] += aRes[3]
    If Len(aRes[4]) > 0
        aTot[5]++
        For nX := 1 to Len(aRes[4])
            Junta(aProb,aRes[4][nX],AllTrim(aDest[nD][1]))
        Next nX
    ElseIf aRes[1]+aRes[2] > 0
        aTot[3]++
    Else
        aTot[4]++
    EndIf
Next nD

//So tira da fila se ficou tudo certo em todas as filiais (e nao foi teste em uma filial so)
If !lSoInclui .And. Empty(cSoGrupo) .And. Len(aDest) > 0 .And. aTot[5] == 0
    TiraFila(cFilOri,aPeriodos)
EndIf

cMsgFim := "Periodos: "+cValToChar(Len(aPeriodos))+cCRLF
cMsgFim += "Filiais de destino: "+cValToChar(Len(aDest))+cCRLF
cMsgFim += "Atualizadas: "+cValToChar(aTot[3])+cCRLF
cMsgFim += "Ja estavam corretas: "+cValToChar(aTot[4])+cCRLF
cMsgFim += "Com problema: "+cValToChar(aTot[5])+cCRLF
cMsgFim += "Itens incluidos: "+cValToChar(aTot[1])+" | Itens corrigidos: "+cValToChar(aTot[2])+cCRLF
If aTot[6] > 0
    cMsgFim += "Periodos ou roteiros ja fechados no destino (nao alterados): "+cValToChar(aTot[6])+cCRLF
EndIf
If Len(aProb) > 0
    cMsgFim += cCRLF+"O QUE PRECISA DE ATENCAO"+cCRLF
    For nX := 1 to Min(Len(aProb),20)
        cMsgFim += cCRLF+aProb[nX][1]+cCRLF
        cMsgFim += "Filiais ("+cValToChar(Len(aProb[nX][2]))+"): "+Lista(aProb[nX][2],25)+cCRLF
    Next nX
    If Len(aProb) > 20
        cMsgFim += cCRLF+"Existem mais "+cValToChar(Len(aProb)-20)+" motivos nao listados."+cCRLF
    EndIf
EndIf
If !lSoInclui
    If !Empty(cSoGrupo)
        cMsgFim += cCRLF+"Foi atualizada somente a filial "+cSoGrupo+". Os periodos continuam na fila para as demais."+cCRLF
    ElseIf aTot[5] > 0
        cMsgFim += cCRLF+"Os periodos continuam na fila ate todas as filiais ficarem corretas."+cCRLF
    EndIf
EndIf
Aviso("Replicador de Periodos", cMsgFim, {"OK"}, 3)
return aTot[5] == 0

/*/{Protheus.doc} VlrInteg
Codigo gravado no campo RCH_XINTEG para Sim (lSim = .T.) ou Nao, conforme as opcoes do dicionario
(ex.: "1=Sim;2=Nao" ou "S=Sim;N=Nao").
@type function
@author Tecsistem
@since 10/12/2026
@param lSim, logical, .T. = codigo do Sim; .F. = codigo do Nao
@return character, codigo
/*/
Static Function VlrInteg(lSim)
Local aOpc   := StrTokArr(AllTrim(GetSx3Cache("RCH_XINTEG","X3_CBOX")),";")
Local cRet   := ""
Local cDesc  := ""
Local nI     := 0
Local nPos   := 0

For nI := 1 to Len(aOpc)
    nPos := At("=",aOpc[nI])
    If nPos > 0 .And. Empty(cRet)
        cDesc := Upper(AllTrim(SubStr(aOpc[nI],nPos+1)))
        If (lSim .And. Left(cDesc,1) == "S") .Or. (!lSim .And. Left(cDesc,1) == "N")
            cRet := AllTrim(Left(aOpc[nI],nPos-1))
        EndIf
    EndIf
Next nI
If Empty(cRet)
    If lSim
        cRet := "S"
    Else
        cRet := "N"
    EndIf
EndIf
return cRet

//Periodos da origem marcados para replicar: {Processo, Periodo, NroPagto}
Static Function FilaPer(cFilOri)
Local aRet   := {}
Local cAlias := ""
Local cQry   := ""
Local oStmt  := Nil

cQry := " SELECT H.RCH_PROCES, H.RCH_PER, H.RCH_NUMPAG "
cQry += " FROM "+RetSQLName('RCH')+" H (NOLOCK) "
cQry += " WHERE H.D_E_L_E_T_ = ' ' "
cQry += " AND H.RCH_FILIAL = ? "
cQry += " AND H.RCH_XINTEG = ? "
cQry += " GROUP BY H.RCH_PROCES, H.RCH_PER, H.RCH_NUMPAG "
cQry += " ORDER BY H.RCH_PROCES, H.RCH_PER, H.RCH_NUMPAG "

oStmt := FWExecStatement():New(cQry)
oStmt:SetString(1,cFilOri)
oStmt:SetString(2,VlrInteg(.T.))
cAlias := oStmt:OpenAlias()
While (cAlias)->(!EOF())
    aaDD(aRet,{(cAlias)->RCH_PROCES,(cAlias)->RCH_PER,(cAlias)->RCH_NUMPAG})
    (cAlias)->(dbSkip())
EndDo
(cAlias)->(dbCloseArea())
oStmt:Destroy()
return aRet

/*/{Protheus.doc} PerAbert
Todos os periodos em aberto da origem (usado pelo Nova Filial): {Processo, Periodo, NroPagto}
@type function
@author Tecsistem
@since 10/12/2026
@param cFilOri, character, filial de origem (RCH_FILIAL)
@return array, periodos
/*/
Static Function PerAbert(cFilOri)
Local aRet   := {}
Local cAlias := ""
Local cQry   := ""
Local oStmt  := Nil

cQry := " SELECT H.RCH_PROCES, H.RCH_PER, H.RCH_NUMPAG "
cQry += " FROM "+RetSQLName('RCH')+" H (NOLOCK) "
cQry += " WHERE H.D_E_L_E_T_ = ' ' "
cQry += " AND H.RCH_FILIAL = ? "
cQry += " AND H.RCH_DTFECH = ' ' "
cQry += " GROUP BY H.RCH_PROCES, H.RCH_PER, H.RCH_NUMPAG "
cQry += " ORDER BY H.RCH_PROCES, H.RCH_PER, H.RCH_NUMPAG "

oStmt := FWExecStatement():New(cQry)
oStmt:SetString(1,cFilOri)
cAlias := oStmt:OpenAlias()
While (cAlias)->(!EOF())
    aaDD(aRet,{(cAlias)->RCH_PROCES,(cAlias)->RCH_PER,(cAlias)->RCH_NUMPAG})
    (cAlias)->(dbSkip())
EndDo
(cAlias)->(dbCloseArea())
oStmt:Destroy()
return aRet

//Campos copiados: todos, menos a filial, o controle da fila e os de fechamento/recibo, que
//pertencem a cada filial.
Static Function CamposRCH()
Local aRet    := {}
Local aStru   := RCH->(DbStruct())
Local aIgnora := {"RCH_FILIAL","RCH_XINTEG","RCH_DTFECH","RCH_NUMREC","RCH_DTINTE","RCH_USERFE"}
Local cCampo  := ""
Local nI      := 0

For nI := 1 to Len(aStru)
    cCampo := AllTrim(aStru[nI][1])
    If Ascan(aIgnora,{|x| x == cCampo}) == 0
        aaDD(aRet,cCampo)
    EndIf
Next nI
return aRet

//Dados da origem por periodo (o periodo completo do cadastro de Periodos):
//{Processo, Periodo, NroPagto, {roteiros RCH}, {cabecalho RFQ}, {calendario RCF}, {calendario dia RCG},
// Fechado na origem, {campos RFQ, campos RCF, campos RCG}}
//Roteiro RCH: {Processo, Periodo, NroPagto, Roteiro, PerSel, {valores na ordem de aCampos}, Recno}
Static Function LeOrigem(cFilOri,aPeriodos,aCampos)
Local aRet   := {}
Local aRots  := {}
Local aVal   := {}
Local aCpos  := {CamposTab("RFQ"),CamposTab("RCF"),CamposTab("RCG")}
Local aRFQ   := {}
Local cAlias := ""
Local cQry   := ""
Local nP     := 0
Local nI     := 0
Local oStmt  := Nil

DbSelectArea("RCH")
For nP := 1 to Len(aPeriodos)
    aRots := {}
    cQry := " SELECT H.R_E_C_N_O_ REC "
    cQry += " FROM "+RetSQLName('RCH')+" H (NOLOCK) "
    cQry += " WHERE H.D_E_L_E_T_ = ' ' "
    cQry += " AND H.RCH_FILIAL = ? "
    cQry += " AND H.RCH_PROCES = ? "
    cQry += " AND H.RCH_PER = ? "
    cQry += " AND H.RCH_NUMPAG = ? "
    cQry += " AND H.RCH_DTFECH = ' ' "
    cQry += " ORDER BY H.RCH_ROTEIR "

    oStmt := FWExecStatement():New(cQry)
    oStmt:SetString(1,cFilOri)
    oStmt:SetString(2,aPeriodos[nP][1])
    oStmt:SetString(3,aPeriodos[nP][2])
    oStmt:SetString(4,aPeriodos[nP][3])
    cAlias := oStmt:OpenAlias()
    While (cAlias)->(!EOF())
        RCH->(DbGoTo((cAlias)->REC))
        aVal := {}
        For nI := 1 to Len(aCampos)
            aaDD(aVal,RCH->(FieldGet(FieldPos(aCampos[nI]))))
        Next nI
        aaDD(aRots,{RCH->RCH_PROCES,RCH->RCH_PER,RCH->RCH_NUMPAG,RCH->RCH_ROTEIR,RCH->RCH_PERSEL,aVal,(cAlias)->REC})
        (cAlias)->(dbSkip())
    EndDo
    (cAlias)->(dbCloseArea())
    oStmt:Destroy()

    aRFQ := LeTab("RFQ",cFilOri,aPeriodos[nP],aCpos[1])
    aaDD(aRet,{aPeriodos[nP][1],aPeriodos[nP][2],aPeriodos[nP][3],aRots,aRFQ,;
               LeTab("RCF",cFilOri,aPeriodos[nP],aCpos[2]),LeTab("RCG",cFilOri,aPeriodos[nP],aCpos[3]),;
               PerFech(aRFQ,aCpos[1]),aCpos})
Next nP
return aRet

//Campos copiados de uma tabela do periodo: todos, menos a filial e o controle da fila.
Static Function CamposTab(cTab)
Local aRet   := {}
Local aStru  := (cTab)->(DbStruct())
Local cCampo := ""
Local nI     := 0

For nI := 1 to Len(aStru)
    cCampo := AllTrim(aStru[nI][1])
    If !(cCampo == cTab+"_FILIAL") .And. !(cCampo == cTab+"_XINTEG")
        aaDD(aRet,cCampo)
    EndIf
Next nI
return aRet

//Campos de processo, periodo e numero de pagamento de cada tabela do periodo.
Static Function CposChave(cTab)
Local aRet := {}

If cTab == "RFQ"
    aRet := {"RFQ_PROCES","RFQ_PERIOD","RFQ_NUMPAG"}
Else
    aRet := {cTab+"_PROCES",cTab+"_PER",cTab+"_SEMANA"}
EndIf
return aRet

//Registros de uma tabela do periodo na filial: {{Recno, {valores na ordem de aCpos}}, ...}
Static Function LeTab(cTab,cFil,aPer,aCpos)
Local aRet   := {}
Local aVal   := {}
Local aChave := CposChave(cTab)
Local cAlias := ""
Local cQry   := ""
Local nI     := 0
Local oStmt  := Nil

cQry := " SELECT T.R_E_C_N_O_ REC "
cQry += " FROM "+RetSQLName(cTab)+" T (NOLOCK) "
cQry += " WHERE T.D_E_L_E_T_ = ' ' "
cQry += " AND T."+cTab+"_FILIAL = ? "
cQry += " AND T."+aChave[1]+" = ? "
cQry += " AND T."+aChave[2]+" = ? "
cQry += " AND T."+aChave[3]+" = ? "
cQry += " ORDER BY T.R_E_C_N_O_ "

oStmt := FWExecStatement():New(cQry)
oStmt:SetString(1,cFil)
oStmt:SetString(2,aPer[1])
oStmt:SetString(3,aPer[2])
oStmt:SetString(4,aPer[3])
cAlias := oStmt:OpenAlias()
DbSelectArea(cTab)
While (cAlias)->(!EOF())
    (cTab)->(DbGoTo((cAlias)->REC))
    aVal := {}
    For nI := 1 to Len(aCpos)
        aaDD(aVal,(cTab)->(FieldGet(FieldPos(aCpos[nI]))))
    Next nI
    aaDD(aRet,{(cAlias)->REC,aVal})
    (cAlias)->(dbSkip())
EndDo
(cAlias)->(dbCloseArea())
oStmt:Destroy()
return aRet

//.T. se o cabecalho do periodo esta fechado (RFQ_STATUS = 2).
Static Function PerFech(aRFQ,aCpos)
Local nPos := Ascan(aCpos,{|x| x == "RFQ_STATUS"})
Local lRet := .F.

If Len(aRFQ) > 0 .And. nPos > 0
    lRet := aRFQ[1][2][nPos] == "2"
EndIf
return lRet

//Filiais de destino: uma por filial da tabela de periodos, menos a origem: {Filial RCH, Filial RCJ}
//Nova Filial com a filial em branco: so as filiais sem nenhum periodo cadastrado (filiais novas).
Static Function Destinos(cFilOri,cSoGrupo,lSoInclui)
Local aSM0    := FWLoadSM0()
Local aRet    := {}
Local cFilRCH := ""
Local nI      := 0

For nI := 1 to Len(aSM0)
    If AllTrim(aSM0[nI][1]) == AllTrim(cEmpAnt)
        cFilRCH := xFilial("RCH",aSM0[nI][2])
        If !(cFilRCH == cFilOri) .And. Ascan(aRet,{|x| x[1] == cFilRCH}) == 0
            If Empty(cSoGrupo) .Or. Left(AllTrim(aSM0[nI][2]),Len(cSoGrupo)) == cSoGrupo
                If !(lSoInclui .And. Empty(cSoGrupo)) .Or. !TemPer(cFilRCH)
                    aaDD(aRet,{cFilRCH,xFilial("RCJ",aSM0[nI][2])})
                EndIf
            EndIf
        EndIf
    EndIf
Next nI
return aRet

//.T. se a filial ja tem algum periodo cadastrado.
Static Function TemPer(cFilRCH)
Local lRet   := .F.
Local cAlias := ""
Local cQry   := ""
Local oStmt  := Nil

cQry := " SELECT COUNT(*) QTDE "
cQry += " FROM "+RetSQLName('RCH')+" H (NOLOCK) "
cQry += " WHERE H.D_E_L_E_T_ = ' ' "
cQry += " AND H.RCH_FILIAL = ? "

oStmt := FWExecStatement():New(cQry)
oStmt:SetString(1,cFilRCH)
cAlias := oStmt:OpenAlias()
lRet := (cAlias)->QTDE > 0
(cAlias)->(dbCloseArea())
oStmt:Destroy()
return lRet

//Replica os periodos para uma filial. Cada periodo e gravado inteiro (cabecalho, roteiros e
//calendario) ou nada. Retorna {Itens incluidos, Itens corrigidos, Periodos/roteiros fechados no destino, {Motivos}}.
Static Function UmDestino(aDest,aOrigem,aCampos,lSoInclui)
Local aProcs := {}
Local aProb  := {}
Local aRet   := {}
Local cMot   := ""
Local nInc   := 0
Local nAlt   := 0
Local nFech  := 0
Local nX     := 0
Local nPos   := 0

For nX := 1 to Len(aOrigem)
    //Periodo fechado na origem nao e copiado
    If !aOrigem[nX][8]
        nPos := Ascan(aProcs,{|x| x[1] == aOrigem[nX][1]})
        If nPos == 0
            aaDD(aProcs,{aOrigem[nX][1],ExisteProc(aDest[2],aOrigem[nX][1])})
            nPos := Len(aProcs)
        EndIf
        If !aProcs[nPos][2]
            cMot := "Processo "+AllTrim(aOrigem[nX][1])+" nao existe nesta filial. Replique antes os Processos."
            If Ascan(aProb,{|x| x == cMot}) == 0
                aaDD(aProb,cMot)
            EndIf
        Else
            aRet := GravaPer(aDest[1],aOrigem[nX],aCampos,lSoInclui)
            nInc  += aRet[1]
            nAlt  += aRet[2]
            nFech += aRet[3]
            If !Empty(aRet[4])
                aaDD(aProb,aRet[4])
            EndIf
        EndIf
    EndIf
Next nX
return {nInc,nAlt,nFech,aProb}

//Grava um periodo completo no destino, numa transacao: cabecalho (RFQ), roteiros (RCH) e
//calendario (RCF e RCG). Periodo fechado no destino nao e alterado.
//Retorna {Incluidos, Corrigidos, Fechados no destino, Motivo do erro ou vazio}.
Static Function GravaPer(cFilDest,aPer,aCampos,lSoInclui)
Local aCpos   := aPer[9]
Local aDRFQ   := LeTab("RFQ",cFilDest,aPer,aCpos[1])
Local aDRCF   := {}
Local aDRCG   := {}
Local cErro   := ""
Local nInc    := 0
Local nAlt    := 0
Local nFech   := 0
Local lOk     := .T.
Local bErro   := Nil

If PerFech(aDRFQ,aCpos[1])
    nFech := 1
Else
    aDRCF := LeTab("RCF",cFilDest,aPer,aCpos[2])
    aDRCG := LeTab("RCG",cFilDest,aPer,aCpos[3])
    bErro := ErrorBlock({|oE| Break(oE)})
    GravaTudo(cFilDest,aPer,aCampos,lSoInclui,aDRFQ,aDRCF,aDRCG,@nInc,@nAlt,@nFech,@cErro,@lOk)
    ErrorBlock(bErro)
EndIf

If !lOk
    nInc := 0
    nAlt := 0
EndIf
return {nInc,nAlt,nFech,cErro}

//Parte da GravaPer que grava, dentro da transacao.
Static Function GravaTudo(cFilDest,aPer,aCampos,lSoInclui,aDRFQ,aDRCF,aDRCG,nInc,nAlt,nFech,cErro,lOk)
Local aRots   := aPer[4]
Local aCpos   := aPer[9]
Local aDest   := {}
Local cPerSel := ""
Local cPeriod := AllTrim(aPer[2])+"/"+AllTrim(aPer[3])
Local nR      := 0
Local oErro   := Nil

Begin Transaction
    Begin Sequence
        //Cabecalho do periodo (e o que aparece no Calendario de Periodos)
        If Len(aPer[5]) > 0
            If Len(aDRFQ) == 0
                lOk := GravaReg("RFQ",0,cFilDest,aPer[5][1][2],aCpos[1])
                nInc++
            ElseIf !lSoInclui .And. !(Assin(aDRFQ) == Assin(aPer[5]))
                lOk := GravaReg("RFQ",aDRFQ[1][1],cFilDest,aPer[5][1][2],aCpos[1])
                nAlt++
            EndIf
        EndIf

        //Roteiros
        For nR := 1 to Len(aRots)
            If !lOk
                Exit
            EndIf
            aDest := BuscaDest(cFilDest,aRots[nR][1],aRots[nR][2],aRots[nR][3],aRots[nR][4])
            If aDest[2]
                nFech++
            ElseIf aDest[1] == 0 .Or. (!lSoInclui .And. Diferente(aDest[1],aRots[nR][6],aCampos))
                cPerSel := PerSelDest(cFilDest,aRots[nR][1],aRots[nR][2],aRots[nR][3],aRots[nR][4],aRots[nR][5])
                lOk := Grava(aDest[1],cFilDest,aRots[nR][6],aCampos,cPerSel)
                If aDest[1] == 0
                    nInc++
                Else
                    nAlt++
                EndIf
            EndIf
        Next nR

        //Calendario: se estiver diferente da origem, e trocado pelo da origem
        If lOk .And. (Len(aDRCF) == 0 .Or. !lSoInclui) .And. !(Assin(aDRCF) == Assin(aPer[6]))
            lOk := TrocaCal("RCF",cFilDest,aDRCF,aPer[6],aCpos[2])
            nAlt++
        EndIf
        If lOk .And. (Len(aDRCG) == 0 .Or. !lSoInclui) .And. !(Assin(aDRCG) == Assin(aPer[7]))
            lOk := TrocaCal("RCG",cFilDest,aDRCG,aPer[7],aCpos[3])
            nAlt++
        EndIf
        If !lOk
            cErro := "Periodo "+cPeriod+" em uso por outro usuario. Nada foi alterado neste periodo. Rode novamente."
        EndIf
    Recover Using oErro
        lOk   := .F.
        cErro := "Erro ao gravar o periodo "+cPeriod
        If ValType(oErro) == "O"
            cErro += ": "+oErro:Description
        EndIf
        cErro += ". Nada foi alterado neste periodo."
    End Sequence
    If !lOk
        DisarmTransaction()
    EndIf
End Transaction
return

//Texto que representa o conteudo dos registros (ordem e espacos a direita nao importam).
Static Function Assin(aRegs)
Local aLin := {}
Local cRet := ""
Local cLin := ""
Local nI   := 0
Local nJ   := 0

For nI := 1 to Len(aRegs)
    cLin := ""
    For nJ := 1 to Len(aRegs[nI][2])
        If ValType(aRegs[nI][2][nJ]) == "D"
            cLin += DToS(aRegs[nI][2][nJ])+"|"
        ElseIf ValType(aRegs[nI][2][nJ]) $ "CM"
            cLin += RTrim(aRegs[nI][2][nJ])+"|"
        Else
            cLin += cValToChar(aRegs[nI][2][nJ])+"|"
        EndIf
    Next nJ
    aaDD(aLin,cLin)
Next nI
aSort(aLin)
For nI := 1 to Len(aLin)
    cRet += aLin[nI]+Chr(10)
Next nI
return cRet

//Inclui (nRec = 0) ou altera um registro de uma tabela do periodo no destino, igual a origem.
Static Function GravaReg(cTab,nRec,cFilDest,aVal,aCpos)
Local lInclui := nRec == 0
Local lRet    := .F.
Local nI      := 0

If !lInclui
    (cTab)->(DbGoTo(nRec))
EndIf
If (cTab)->(RecLock(cTab,lInclui))
    (cTab)->(FieldPut(FieldPos(cTab+"_FILIAL"),cFilDest))
    For nI := 1 to Len(aCpos)
        (cTab)->(FieldPut(FieldPos(aCpos[nI]),aVal[nI]))
    Next nI
    (cTab)->(MsUnlock())
    lRet := .T.
EndIf
return lRet

//Troca o calendario do periodo no destino pelo da origem: apaga o do destino e inclui o da origem.
Static Function TrocaCal(cTab,cFilDest,aDestRegs,aOriRegs,aCpos)
Local lRet := .T.
Local nI   := 0

For nI := 1 to Len(aDestRegs)
    (cTab)->(DbGoTo(aDestRegs[nI][1]))
    If (cTab)->(RecLock(cTab,.F.))
        (cTab)->(DbDelete())
        (cTab)->(MsUnlock())
    Else
        lRet := .F.
        Exit
    EndIf
Next nI
For nI := 1 to Len(aOriRegs)
    If lRet
        lRet := GravaReg(cTab,0,cFilDest,aOriRegs[nI][2],aCpos)
    EndIf
Next nI
return lRet

//Roteiro do periodo no destino: {Recno (0 se nao existe), Fechado}
Static Function BuscaDest(cFilDest,cProc,cPer,cNumPag,cRoteir)
Local aRet   := {0,.F.}
Local cAlias := ""
Local cQry   := ""
Local oStmt  := Nil

cQry := " SELECT H.R_E_C_N_O_ REC, H.RCH_DTFECH "
cQry += " FROM "+RetSQLName('RCH')+" H (NOLOCK) "
cQry += " WHERE H.D_E_L_E_T_ = ' ' "
cQry += " AND H.RCH_FILIAL = ? "
cQry += " AND H.RCH_PROCES = ? "
cQry += " AND H.RCH_PER = ? "
cQry += " AND H.RCH_NUMPAG = ? "
cQry += " AND H.RCH_ROTEIR = ? "

oStmt := FWExecStatement():New(cQry)
oStmt:SetString(1,cFilDest)
oStmt:SetString(2,cProc)
oStmt:SetString(3,cPer)
oStmt:SetString(4,cNumPag)
oStmt:SetString(5,cRoteir)
cAlias := oStmt:OpenAlias()
If (cAlias)->(!EOF())
    aRet := {(cAlias)->REC,!Empty((cAlias)->RCH_DTFECH)}
EndIf
(cAlias)->(dbCloseArea())
oStmt:Destroy()
return aRet

//.T. se o processo existe no destino.
Static Function ExisteProc(cFilRCJ,cProc)
Local lRet   := .F.
Local cAlias := ""
Local cQry   := ""
Local oStmt  := Nil

cQry := " SELECT COUNT(*) QTDE "
cQry += " FROM "+RetSQLName('RCJ')+" J (NOLOCK) "
cQry += " WHERE J.D_E_L_E_T_ = ' ' "
cQry += " AND J.RCJ_FILIAL = ? "
cQry += " AND J.RCJ_CODIGO = ? "

oStmt := FWExecStatement():New(cQry)
oStmt:SetString(1,cFilRCJ)
oStmt:SetString(2,cProc)
cAlias := oStmt:OpenAlias()
lRet := (cAlias)->QTDE > 0
(cAlias)->(dbCloseArea())
oStmt:Destroy()
return lRet

//Periodo ativo (RCH_PERSEL): so pode haver um ativo por processo+roteiro na filial.
//Se a origem esta ativa mas o destino ja tem outro periodo ativo para o mesmo processo+roteiro,
//grava como "2" (nao ativo) para nao deixar dois ativos no destino.
Static Function PerSelDest(cFilDest,cProc,cPer,cNumPag,cRoteir,cPerSel)
Local cRet   := cPerSel
Local cAlias := ""
Local cQry   := ""
Local oStmt  := Nil

If cPerSel == "1"
    cQry := " SELECT COUNT(*) QTDE "
    cQry += " FROM "+RetSQLName('RCH')+" H (NOLOCK) "
    cQry += " WHERE H.D_E_L_E_T_ = ' ' "
    cQry += " AND H.RCH_FILIAL = ? "
    cQry += " AND H.RCH_PROCES = ? "
    cQry += " AND H.RCH_ROTEIR = ? "
    cQry += " AND H.RCH_PERSEL = '1' "
    cQry += " AND (H.RCH_PER <> ? OR H.RCH_NUMPAG <> ?) "

    oStmt := FWExecStatement():New(cQry)
    oStmt:SetString(1,cFilDest)
    oStmt:SetString(2,cProc)
    oStmt:SetString(3,cRoteir)
    oStmt:SetString(4,cPer)
    oStmt:SetString(5,cNumPag)
    cAlias := oStmt:OpenAlias()
    If (cAlias)->QTDE > 0
        cRet := "2"
    EndIf
    (cAlias)->(dbCloseArea())
    oStmt:Destroy()
EndIf
return cRet

//.T. se algum campo do roteiro no destino esta diferente da origem (o periodo ativo e tratado a parte).
Static Function Diferente(nRec,aVal,aCampos)
Local lRet := .F.
Local nI   := 0

RCH->(DbGoTo(nRec))
For nI := 1 to Len(aCampos)
    If !(aCampos[nI] == "RCH_PERSEL") .And. !Igual(RCH->(FieldGet(FieldPos(aCampos[nI]))),aVal[nI])
        lRet := .T.
        Exit
    EndIf
Next nI
return lRet

//Compara dois valores ignorando espacos a direita.
Static Function Igual(xA,xB)
Local lRet := .F.

If ValType(xA) == ValType(xB)
    If ValType(xA) $ "CM"
        lRet := RTrim(xA) == RTrim(xB)
    Else
        lRet := xA == xB
    EndIf
EndIf
return lRet

//Inclui (nRec = 0) ou corrige um roteiro no destino, igual a origem. Retorna .F. se nao conseguiu travar.
Static Function Grava(nRec,cFilDest,aVal,aCampos,cPerSel)
Local lInclui := nRec == 0
Local lRet    := .F.
Local nI      := 0

If !lInclui
    RCH->(DbGoTo(nRec))
EndIf
If RCH->(RecLock("RCH",lInclui))
    RCH->RCH_FILIAL := cFilDest
    For nI := 1 to Len(aCampos)
        RCH->(FieldPut(FieldPos(aCampos[nI]),aVal[nI]))
    Next nI
    RCH->RCH_PERSEL := cPerSel
    If RCH->(FieldPos("RCH_XINTEG")) > 0
        RCH->RCH_XINTEG := VlrInteg(.F.)
    EndIf
    RCH->(MsUnlock())
    lRet := .T.
EndIf
return lRet

//Tira da fila (Integra? = Nao) todos os roteiros dos periodos replicados na origem, inclusive os
//fechados (que nao sao copiados), para o periodo nao ficar preso na fila.
Static Function TiraFila(cFilOri,aPeriodos)
Local cNao   := VlrInteg(.F.)
Local cAlias := ""
Local cQry   := ""
Local nP     := 0
Local oStmt  := Nil

For nP := 1 to Len(aPeriodos)
    cQry := " SELECT H.R_E_C_N_O_ REC "
    cQry += " FROM "+RetSQLName('RCH')+" H (NOLOCK) "
    cQry += " WHERE H.D_E_L_E_T_ = ' ' "
    cQry += " AND H.RCH_FILIAL = ? "
    cQry += " AND H.RCH_PROCES = ? "
    cQry += " AND H.RCH_PER = ? "
    cQry += " AND H.RCH_NUMPAG = ? "

    oStmt := FWExecStatement():New(cQry)
    oStmt:SetString(1,cFilOri)
    oStmt:SetString(2,aPeriodos[nP][1])
    oStmt:SetString(3,aPeriodos[nP][2])
    oStmt:SetString(4,aPeriodos[nP][3])
    cAlias := oStmt:OpenAlias()
    While (cAlias)->(!EOF())
        RCH->(DbGoTo((cAlias)->REC))
        If !(RCH->RCH_XINTEG == cNao) .And. RCH->(RecLock("RCH",.F.))
            RCH->RCH_XINTEG := cNao
            RCH->(MsUnlock())
        EndIf
        (cAlias)->(dbSkip())
    EndDo
    (cAlias)->(dbCloseArea())
    oStmt:Destroy()
Next nP
return

//Junta a filial na lista de problemas pelo mesmo motivo: {Motivo, {Filiais}}
Static Function Junta(aProb,cMotivo,cFil)
Local nPos := Ascan(aProb,{|x| x[1] == cMotivo})

If nPos == 0
    aaDD(aProb,{cMotivo,{}})
    nPos := Len(aProb)
EndIf
aaDD(aProb[nPos][2],cFil)
return

//Junta os codigos separados por virgula, ate nMax.
Static Function Lista(aCod,nMax)
Local cRet := ""
Local nX   := 0

For nX := 1 to Min(Len(aCod),nMax)
    If nX > 1
        cRet += ", "
    EndIf
    cRet += aCod[nX]
Next nX
If Len(aCod) > nMax
    cRet += " e outras "+cValToChar(Len(aCod)-nMax)
EndIf
return cRet
