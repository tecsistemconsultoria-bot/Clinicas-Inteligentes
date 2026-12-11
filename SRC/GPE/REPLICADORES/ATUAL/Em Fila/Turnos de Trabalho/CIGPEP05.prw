#include "totvs.ch"
#include "topconn.ch"

/*/{Protheus.doc} CIGPEP05
Replicador Em fila -> Turnos de Trabalho (SR6 / GPEA080).
Copia da filial de origem (grupo do MV_FILREPL, ex.: 0001) os turnos marcados com R6_XINTEGR='S'
para os demais grupos de filial: inclui o turno que falta e altera o que esta diferente.
A gravacao e feita pela rotina padrao de Turnos (GPEA080), um grupo de filial por vez.
O turno so sai da fila se ficou igual a origem em todos os grupos.
ATENCAO: o CIGPEP06 (Nova Filial) chama este fonte com U_CIGPEP05(.T.) (compilar os dois juntos).
@type function
@author Tecsistem
@since 07/12/2026
/*/
User Function CIGPEP05(lNovaFil)
Local cGrpOri  := Left(AllTrim(SuperGetMV("MV_FILREPL",.F.,"0001")),4)
Local aTurnos  := {}
Local cSoGrupo := ""

Default lNovaFil := .F.

If lNovaFil
    //Nova Filial: copia o que falta (chamado pelo CIGPEP06)
    If PedeFil(@cSoGrupo)
        Processa({||ExecRepl(.T.,{},cSoGrupo,cGrpOri)}, "Aguarde...", "Replicador de Turnos...",.F. )
    EndIf
Else
    aTurnos := TurnosFila(cGrpOri)
    If Len(aTurnos) == 0
        MsgInfo("Nenhum turno da filial "+cGrpOri+" esta marcado para replicar (campo Replicador = Sim).","Replicador de Turnos")
    ElseIf PedeFil(@cSoGrupo)
        Processa({||ExecRepl(.F.,aTurnos,cSoGrupo,cGrpOri)}, "Aguarde...", "Replicador de Turnos...",.F. )
    EndIf
EndIf
return

/*/{Protheus.doc} PedeFil
Pergunta a filial de destino (vazio = todas).
@type function
@author Tecsistem
@since 07/12/2026
@param cSoGrupo, character, por referencia: grupo informado (4 posicoes) ou vazio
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
    If ParamBox(aPergs,"Replicador de Turnos",@aResp,,,,,,,,.F.,.F.)
        cGrupo := PadR(AllTrim(cValToChar(aResp[1])),6)
        If !Empty(cGrupo) .And. Len(AllTrim(cGrupo)) < 4
            MsgAlert("Informe ao menos as 4 primeiras posicoes da filial. Exemplo: 0013.","Replicador de Turnos")
        Else
            cSoGrupo  := AllTrim(Left(cGrupo,4))
            lRet      := .T.
            lContinua := .F.
        EndIf
    Else
        lContinua := .F.
    EndIf
EndDo
return lRet

/*/{Protheus.doc} ExecRepl
Replica os turnos e mostra o resumo. Usada pelo Em fila e pelo Nova Filial.
@type function
@author Tecsistem
@since 07/12/2026
@param lSoInclui, logical, .T. = so inclui turnos que faltam (Nova Filial); .F. = inclui e altera (Em fila)
@param aTurnos, array, turnos da origem a replicar; vazio = todos os turnos da origem
@param cSoGrupo, character, unico grupo de destino (vazio = todos)
@param cGrpOri, character, grupo de origem (4 posicoes)
@return logical, .T. se nao houve problema
/*/
Static Function ExecRepl(lSoInclui,aTurnos,cSoGrupo,cGrpOri)
Local aCampos := CamposSR6()
Local aOrigem := {}
Local aGrupos := {}
Local aProb   := {}
Local aRes    := {}
Local aTot    := {0,0,0,0,0}
Local nG      := 0
Local nX      := 0
Local cCRLF   := Chr(13)+Chr(10)
Local cMsgFim := ""
Local cFilBkp := cFilAnt

IncProc("Lendo os turnos da filial "+cGrpOri)
aOrigem := LeOrigem(cGrpOri,aTurnos,aCampos)
aGrupos := Destinos(cGrpOri,cSoGrupo,lSoInclui)

ProcRegua(Len(aGrupos))
For nG := 1 to Len(aGrupos)
    IncProc("Filial "+Left(aGrupos[nG],4)+" ("+cValToChar(nG)+" de "+cValToChar(Len(aGrupos))+")")
    ProcessMessages()
    //aGrupos: filial representante do grupo (6 posicoes)
    cFilAnt := aGrupos[nG]
    aRes    := Grupo(aOrigem,aCampos,lSoInclui)
    cFilAnt := cFilBkp
    //aRes: {Turnos incluidos, Turnos alterados, {Motivos}}
    aTot[1] += aRes[1]
    aTot[2] += aRes[2]
    If Len(aRes[3]) > 0
        aTot[5]++
        For nX := 1 to Len(aRes[3])
            Junta(aProb,aRes[3][nX],Left(aGrupos[nG],4))
        Next nX
    ElseIf aRes[1]+aRes[2] > 0
        aTot[3]++
    Else
        aTot[4]++
    EndIf
Next nG
cFilAnt := cFilBkp

//So tira da fila se ficou tudo igual em todos os grupos (e nao foi teste em um grupo so)
If !lSoInclui .And. Empty(cSoGrupo) .And. Len(aGrupos) > 0 .And. aTot[5] == 0
    TiraFila(cGrpOri,aTurnos)
EndIf

cMsgFim := "Filiais de destino: "+cValToChar(Len(aGrupos))+cCRLF
cMsgFim += "Atualizadas: "+cValToChar(aTot[3])+cCRLF
cMsgFim += "Ja estavam corretas: "+cValToChar(aTot[4])+cCRLF
cMsgFim += "Com problema: "+cValToChar(aTot[5])+cCRLF
cMsgFim += "Turnos incluidos: "+cValToChar(aTot[1])+" | Turnos alterados: "+cValToChar(aTot[2])+cCRLF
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
        cMsgFim += cCRLF+"Foi atualizada somente a filial "+cSoGrupo+". Os turnos continuam na fila para as demais."+cCRLF
    ElseIf aTot[5] > 0
        cMsgFim += cCRLF+"Os turnos continuam na fila ate todas as filiais ficarem corretas."+cCRLF
    EndIf
EndIf
Aviso("Replicador de Turnos", cMsgFim, {"OK"}, 3)
return aTot[5] == 0

//Turnos da origem marcados para replicar.
Static Function TurnosFila(cGrpOri)
Local aRet   := {}
Local cAlias := ""
Local cQry   := ""
Local oStmt  := Nil

cQry := " SELECT T.R6_TURNO "
cQry += " FROM "+RetSQLName('SR6')+" T (NOLOCK) "
cQry += " WHERE T.D_E_L_E_T_ = ' ' "
cQry += " AND T.R6_FILIAL = ? "
cQry += " AND T.R6_XINTEGR = 'S' "
cQry += " ORDER BY T.R6_TURNO "

oStmt := FWExecStatement():New(cQry)
oStmt:SetString(1,cGrpOri)
cAlias := oStmt:OpenAlias()
While (cAlias)->(!EOF())
    aaDD(aRet,(cAlias)->R6_TURNO)
    (cAlias)->(dbSkip())
EndDo
(cAlias)->(dbCloseArea())
oStmt:Destroy()
return aRet

//Campos copiados (os mesmos que a Nova Filial ja copiava), so os que existem na tabela.
Static Function CamposSR6()
Local aRet   := {}
Local aLista := {"R6_DESC","R6_HRNORMA","R6_HRDESC","R6_DIAVTRA","R6_DDIFVTR","R6_DIAUTEI",;
                 "R6_HORMENO","R6_HORMAIS","R6_REFEINI","R6_REFEFIM","R6_ASFOLGA","R6_NONAHOR",;
                 "R6_TPEXT","R6_TPEXTN","R6_APODFER","R6_TPEXFER","R6_TPEXFEN","R6_INIHNOT",;
                 "R6_FIMHNOT","R6_MINHNOT","R6_ACRENOT","R6_EXTNOT","R6_HNOTFAL","R6_HNOTSAI",;
                 "R6_HNOTATR","R6_APTPMAR","R6_AUTOSAI","R6_HNOTTAB","R6_HNOTTBI","R6_HRINTER",;
                 "R6_HEINTER","R6_INTERNT","R6_REVEZAM","R6_TNOOPC","R6_IDACREN","R6_AUTOHEF",;
                 "R6_MCIMPJC","R6_TPJORN","R6_DTPJOR","R6_ABINTJ","R6_ESNOTU","R6_TPJOR1"}
Local nI     := 0

For nI := 1 to Len(aLista)
    If SR6->(FieldPos(aLista[nI])) > 0
        aaDD(aRet,aLista[nI])
    EndIf
Next nI
return aRet

//Le os turnos da origem: {Turno, {valores na ordem de aCampos}}
Static Function LeOrigem(cGrpOri,aTurnos,aCampos)
Local aRet   := {}
Local aVal   := {}
Local cAlias := ""
Local cQry   := ""
Local nI     := 0
Local oStmt  := Nil

cQry := " SELECT T.R_E_C_N_O_ REC "
cQry += " FROM "+RetSQLName('SR6')+" T (NOLOCK) "
cQry += " WHERE T.D_E_L_E_T_ = ' ' "
cQry += " AND T.R6_FILIAL = ? "
cQry += " ORDER BY T.R6_TURNO "

oStmt := FWExecStatement():New(cQry)
oStmt:SetString(1,cGrpOri)
cAlias := oStmt:OpenAlias()
DbSelectArea("SR6")
While (cAlias)->(!EOF())
    SR6->(DbGoTo((cAlias)->REC))
    If Len(aTurnos) == 0 .Or. Ascan(aTurnos,{|x| x == SR6->R6_TURNO}) > 0
        aVal := {}
        For nI := 1 to Len(aCampos)
            aaDD(aVal,SR6->(FieldGet(FieldPos(aCampos[nI]))))
        Next nI
        aaDD(aRet,{SR6->R6_TURNO,aVal})
    EndIf
    (cAlias)->(dbSkip())
EndDo
(cAlias)->(dbCloseArea())
oStmt:Destroy()
return aRet

//Grupos de destino: a menor filial de cada grupo de 4 posicoes, menos a origem.
//Nova Filial: so os grupos com algum turno da origem faltando (comparando pelo codigo).
Static Function Destinos(cGrpOri,cSoGrupo,lSoInclui)
Local aRet   := {}
Local cAlias := GetNextAlias()
Local cQry   := ""

cQry := " SELECT MIN(F.M0_CODFIL) FILIAL "
cQry += " FROM SYS_COMPANY F (NOLOCK) "
cQry += " WHERE F.D_E_L_E_T_ = ' ' "
cQry += " AND F.M0_CODIGO = '"+cEmpAnt+"' "
cQry += " AND LEFT(F.M0_CODFIL,4) <> '"+cGrpOri+"' "
If !Empty(cSoGrupo)
    cQry += " AND LEFT(F.M0_CODFIL,4) = '"+cSoGrupo+"' "
EndIf
If lSoInclui
    cQry += " AND EXISTS ( "
    cQry += "    SELECT 1 FROM "+RetSQLName('SR6')+" O (NOLOCK) "
    cQry += "    WHERE O.D_E_L_E_T_ = ' ' "
    cQry += "    AND O.R6_FILIAL = '"+cGrpOri+"' "
    cQry += "    AND NOT EXISTS ( "
    cQry += "       SELECT 1 FROM "+RetSQLName('SR6')+" D (NOLOCK) "
    cQry += "       WHERE D.D_E_L_E_T_ = ' ' "
    cQry += "       AND D.R6_FILIAL = LEFT(F.M0_CODFIL,4) "
    cQry += "       AND D.R6_TURNO = O.R6_TURNO ) ) "
EndIf
cQry += " GROUP BY LEFT(F.M0_CODFIL,4) "
cQry += " ORDER BY 1 "

dbUseArea(.T., "TOPCONN", TcGenQry(,,cQry), cAlias, .F., .T.)
While (cAlias)->(!EOF())
    aaDD(aRet,(cAlias)->FILIAL)
    (cAlias)->(dbSkip())
EndDo
(cAlias)->(dbCloseArea())
return aRet

//Copia os turnos para o grupo da filial corrente (cFilAnt). Retorna {Incluidos, Alterados, {Motivos}}.
Static Function Grupo(aOrigem,aCampos,lSoInclui)
Local aProb   := {}
Local aAuto   := {}
Local cFilSR6 := xFilial("SR6")
Local cTurno  := ""
Local cMotivo := ""
Local nInc    := 0
Local nAlt    := 0
Local nX      := 0
Local nI      := 0
Local nOpc    := 0
Local lExiste := .F.

DbSelectArea("SR6")
SR6->(DbSetOrder(1))
For nX := 1 to Len(aOrigem)
    cTurno  := aOrigem[nX][1]
    lExiste := SR6->(DbSeek(cFilSR6+cTurno))
    nOpc    := 0
    If !lExiste
        nOpc := 3
    ElseIf !lSoInclui .And. Diferente(aOrigem[nX][2],aCampos)
        nOpc := 4
    EndIf
    If nOpc > 0
        //A filial vai completa (com espacos): sem isso a alteracao nao encontra o turno
        aAuto := {{"R6_FILIAL",cFilSR6,Nil},{"R6_TURNO",cTurno,Nil}}
        For nI := 1 to Len(aCampos)
            aaDD(aAuto,{aCampos[nI],aOrigem[nX][2][nI],Nil})
        Next nI
        If SR6->(FieldPos("R6_XINTEGR")) > 0
            aaDD(aAuto,{"R6_XINTEGR","N",Nil})
        EndIf
        cMotivo := ExecTurno(aAuto,nOpc)
        //Confere no banco
        If Empty(cMotivo)
            If !SR6->(DbSeek(cFilSR6+cTurno))
                cMotivo := "nao foi gravado"
            ElseIf Diferente(aOrigem[nX][2],aCampos)
                cMotivo := "foi gravado, mas ficou diferente da filial de origem"
            EndIf
        EndIf
        If Empty(cMotivo)
            If nOpc == 3
                nInc++
            Else
                nAlt++
            EndIf
        Else
            aaDD(aProb,"Turno "+AllTrim(cTurno)+": "+cMotivo)
        EndIf
    EndIf
Next nX
return {nInc,nAlt,aProb}

//Executa a rotina padrao de Turnos. Retorna o motivo do erro ou vazio.
Static Function ExecTurno(aAuto,nOpc)
Local aLog   := {}
Local cRet   := ""
Local nI     := 0
Local oErro  := Nil
Local bErro  := ErrorBlock({|oE| Break(oE)})
Private lMsErroAuto    := .F.
Private lMsHelpAuto    := .T.
Private lAutoErrNoFile := .T.

Begin Sequence
    MSExecAuto({|x,y| GPEA080(x,y)},aAuto,nOpc)
    If lMsErroAuto
        aLog := GetAutoGRLog()
        For nI := 1 to Min(Len(aLog),3)
            If !Empty(aLog[nI])
                cRet += AllTrim(StrTran(StrTran(aLog[nI],Chr(13)," "),Chr(10)," "))+" "
            EndIf
        Next nI
        If Empty(cRet)
            cRet := "o cadastro de Turnos recusou a gravacao"
        EndIf
    EndIf
Recover Using oErro
    cRet := "erro ao gravar"
    If ValType(oErro) == "O"
        cRet += ": "+oErro:Description
    EndIf
End Sequence
ErrorBlock(bErro)
return AllTrim(cRet)

//.T. se algum campo do turno posicionado no SR6 esta diferente da origem.
Static Function Diferente(aVal,aCampos)
Local lRet := .F.
Local nI   := 0

For nI := 1 to Len(aCampos)
    If !Igual(SR6->(FieldGet(FieldPos(aCampos[nI]))),aVal[nI])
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

//Tira da fila os turnos replicados (origem).
Static Function TiraFila(cGrpOri,aTurnos)
Local cAlias := ""
Local cQry   := ""
Local oStmt  := Nil

cQry := " SELECT T.R_E_C_N_O_ REC "
cQry += " FROM "+RetSQLName('SR6')+" T (NOLOCK) "
cQry += " WHERE T.D_E_L_E_T_ = ' ' "
cQry += " AND T.R6_FILIAL = ? "
cQry += " AND T.R6_XINTEGR = 'S' "

oStmt := FWExecStatement():New(cQry)
oStmt:SetString(1,cGrpOri)
cAlias := oStmt:OpenAlias()
DbSelectArea("SR6")
While (cAlias)->(!EOF())
    SR6->(DbGoTo((cAlias)->REC))
    If Ascan(aTurnos,{|x| x == SR6->R6_TURNO}) > 0 .And. SR6->(RecLock("SR6",.F.))
        SR6->R6_XINTEGR := "N"
        SR6->(MsUnlock())
    EndIf
    (cAlias)->(dbSkip())
EndDo
(cAlias)->(dbCloseArea())
oStmt:Destroy()
return

//Junta o grupo na lista de problemas pelo mesmo motivo: {Motivo, {Grupos}}
Static Function Junta(aProb,cMotivo,cGrupo)
Local nPos := Ascan(aProb,{|x| x[1] == cMotivo})

If nPos == 0
    aaDD(aProb,{cMotivo,{}})
    nPos := Len(aProb)
EndIf
aaDD(aProb[nPos][2],cGrupo)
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
