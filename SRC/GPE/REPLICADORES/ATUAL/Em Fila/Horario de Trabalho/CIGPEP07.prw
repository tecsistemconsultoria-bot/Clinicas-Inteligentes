#include "totvs.ch"
#include "topconn.ch"

/*/{Protheus.doc} CIGPEP07
Replicador Em fila -> Horario de Trabalho (SPJ / tabela de horario padrao).
Copia da filial de origem (grupo do MV_FILREPL, ex.: 0001) os turnos marcados com PJ_XINTEGR='S'
para os demais grupos de filial: inclui os dias que faltam e corrige os que estao diferentes.
A copia e feita dia a dia (turno + semana + dia), campo a campo, igual a origem.
O turno so sai da fila se ficou igual a origem em todos os grupos.
ATENCAO: o CIGPEP08 (Nova Filial) chama este fonte com U_CIGPEP07(.T.) (compilar os dois juntos).
@type function
@author Tecsistem
@since 07/12/2026
/*/
User Function CIGPEP07(lNovaFil)
Local cGrpOri  := Left(AllTrim(SuperGetMV("MV_FILREPL",.F.,"0001")),4)
Local aTurnos  := {}
Local cSoGrupo := ""

Default lNovaFil := .F.

If lNovaFil
    //Nova Filial: copia o que falta (chamado pelo CIGPEP08)
    If PedeFil(@cSoGrupo)
        Processa({||ExecRepl(.T.,{},cSoGrupo,cGrpOri)}, "Aguarde...", "Replicador de Horarios...",.F. )
    EndIf
Else
    aTurnos := TurnosFila(cGrpOri)
    If Len(aTurnos) == 0
        MsgInfo("Nenhum turno da filial "+cGrpOri+" esta marcado para replicar (campo Replicador = Sim).","Replicador de Horarios")
    ElseIf PedeFil(@cSoGrupo)
        Processa({||ExecRepl(.F.,aTurnos,cSoGrupo,cGrpOri)}, "Aguarde...", "Replicador de Horarios...",.F. )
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
    If ParamBox(aPergs,"Replicador de Horarios",@aResp,,,,,,,,.F.,.F.)
        cGrupo := PadR(AllTrim(cValToChar(aResp[1])),6)
        If !Empty(cGrupo) .And. Len(AllTrim(cGrupo)) < 4
            MsgAlert("Informe ao menos as 4 primeiras posicoes da filial. Exemplo: 0013.","Replicador de Horarios")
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
Replica os horarios e mostra o resumo. Usada pelo Em fila e pelo Nova Filial.
@type function
@author Tecsistem
@since 07/12/2026
@param lSoInclui, logical, .T. = so inclui dias que faltam (Nova Filial); .F. = inclui e corrige (Em fila)
@param aTurnos, array, turnos da origem a replicar; vazio = todos os turnos da origem
@param cSoGrupo, character, unico grupo de destino (vazio = todos)
@param cGrpOri, character, grupo de origem (4 posicoes)
@return logical, .T. se nao houve problema
/*/
Static Function ExecRepl(lSoInclui,aTurnos,cSoGrupo,cGrpOri)
Local aCampos := CamposSPJ()
Local aOrigem := {}
Local aGrupos := {}
Local aProb   := {}
Local aRes    := {}
Local aTot    := {0,0,0,0,0}
Local nG      := 0
Local nX      := 0
Local cCRLF   := Chr(13)+Chr(10)
Local cMsgFim := ""
Local lTsRep  := SuperGetMV("MV_TSREP",.F.,.F.)

IncProc("Lendo os horarios da filial "+cGrpOri)
aOrigem := LeOrigem(cGrpOri,aTurnos,aCampos)
aGrupos := Destinos(cGrpOri,cSoGrupo,lSoInclui)

ProcRegua(Len(aGrupos))
For nG := 1 to Len(aGrupos)
    IncProc("Filial "+aGrupos[nG]+" ("+cValToChar(nG)+" de "+cValToChar(Len(aGrupos))+")")
    ProcessMessages()
    aRes := Grupo(aGrupos[nG],aOrigem,aCampos,lSoInclui)
    //aRes: {Dias incluidos, Dias corrigidos, Problemas {Motivo}}
    aTot[1] += aRes[1]
    aTot[2] += aRes[2]
    If Len(aRes[3]) > 0
        aTot[5]++
        For nX := 1 to Len(aRes[3])
            Junta(aProb,aRes[3][nX],aGrupos[nG])
        Next nX
    ElseIf aRes[1]+aRes[2] > 0
        aTot[3]++
    Else
        aTot[4]++
    EndIf
Next nG

//So tira da fila se ficou tudo igual em todos os grupos (e nao foi teste em um grupo so)
If !lSoInclui .And. Empty(cSoGrupo) .And. Len(aGrupos) > 0 .And. aTot[5] == 0
    TiraFila(cGrpOri,aTurnos)
EndIf

cMsgFim := "Filiais de destino: "+cValToChar(Len(aGrupos))+cCRLF
cMsgFim += "Atualizadas: "+cValToChar(aTot[3])+cCRLF
cMsgFim += "Ja estavam corretas: "+cValToChar(aTot[4])+cCRLF
cMsgFim += "Com problema: "+cValToChar(aTot[5])+cCRLF
cMsgFim += "Dias incluidos: "+cValToChar(aTot[1])+" | Dias corrigidos: "+cValToChar(aTot[2])+cCRLF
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
If lTsRep
    cMsgFim += cCRLF+"Atencao: o parametro MV_TSREP esta ativo. Esta rotina nao envia os horarios ao TSA (relogio)."+cCRLF
EndIf
If !lSoInclui
    If !Empty(cSoGrupo)
        cMsgFim += cCRLF+"Foi atualizada somente a filial "+cSoGrupo+". Os turnos continuam na fila para as demais."+cCRLF
    ElseIf aTot[5] > 0
        cMsgFim += cCRLF+"Os turnos continuam na fila ate todas as filiais ficarem corretas."+cCRLF
    EndIf
EndIf
Aviso("Replicador de Horarios", cMsgFim, {"OK"}, 3)
return aTot[5] == 0

//Turnos da origem marcados para replicar.
Static Function TurnosFila(cGrpOri)
Local aRet   := {}
Local cAlias := ""
Local cQry   := ""
Local oStmt  := Nil

cQry := " SELECT DISTINCT J.PJ_TURNO "
cQry += " FROM "+RetSQLName('SPJ')+" J (NOLOCK) "
cQry += " WHERE J.D_E_L_E_T_ = ' ' "
cQry += " AND J.PJ_FILIAL = ? "
cQry += " AND J.PJ_XINTEGR = 'S' "
cQry += " ORDER BY J.PJ_TURNO "

oStmt := FWExecStatement():New(cQry)
oStmt:SetString(1,cGrpOri)
cAlias := oStmt:OpenAlias()
While (cAlias)->(!EOF())
    aaDD(aRet,(cAlias)->PJ_TURNO)
    (cAlias)->(dbSkip())
EndDo
(cAlias)->(dbCloseArea())
oStmt:Destroy()
return aRet

//Campos copiados: todos os da tabela, menos a filial, o controle da fila e o controle do TSA.
Static Function CamposSPJ()
Local aRet    := {}
Local aStru   := SPJ->(DbStruct())
Local aIgnora := {"PJ_FILIAL","PJ_XINTEGR","PJ_RHEXP"}
Local cCampo  := ""
Local nI      := 0

For nI := 1 to Len(aStru)
    cCampo := AllTrim(aStru[nI][1])
    If Ascan(aIgnora,{|x| x == cCampo}) == 0
        aaDD(aRet,cCampo)
    EndIf
Next nI
return aRet

//Le os dias da origem: {Chave turno+semana+dia, Turno, {valores na ordem de aCampos}}
Static Function LeOrigem(cGrpOri,aTurnos,aCampos)
Local aRet   := {}
Local aVal   := {}
Local cAlias := GetNextAlias()
Local cQry   := ""
Local nI     := 0

cQry := " SELECT J.R_E_C_N_O_ REC "
cQry += " FROM "+RetSQLName('SPJ')+" J (NOLOCK) "
cQry += " WHERE J.D_E_L_E_T_ = ' ' "
cQry += " AND J.PJ_FILIAL = '"+cGrpOri+"' "
cQry += " ORDER BY J.PJ_TURNO, J.PJ_SEMANA, J.PJ_DIA "

DbSelectArea("SPJ")
dbUseArea(.T., "TOPCONN", TcGenQry(,,cQry), cAlias, .F., .T.)
While (cAlias)->(!EOF())
    SPJ->(DbGoTo((cAlias)->REC))
    If Len(aTurnos) == 0 .Or. Ascan(aTurnos,{|x| x == SPJ->PJ_TURNO}) > 0
        aVal := {}
        For nI := 1 to Len(aCampos)
            aaDD(aVal,SPJ->(FieldGet(FieldPos(aCampos[nI]))))
        Next nI
        aaDD(aRet,{SPJ->(PJ_TURNO+PJ_SEMANA+PJ_DIA),SPJ->PJ_TURNO,aVal})
    EndIf
    (cAlias)->(dbSkip())
EndDo
(cAlias)->(dbCloseArea())
return aRet

//Grupos de destino (uma filial representante por grupo de 4 posicoes), menos a origem.
//Nova Filial: so os grupos com algum dia da origem faltando.
Static Function Destinos(cGrpOri,cSoGrupo,lSoInclui)
Local aRet   := {}
Local cAlias := GetNextAlias()
Local cQry   := ""

cQry := " SELECT LEFT(F.M0_CODFIL,4) GRUPO "
cQry += " FROM SYS_COMPANY F (NOLOCK) "
cQry += " WHERE F.D_E_L_E_T_ = ' ' "
cQry += " AND F.M0_CODIGO = '"+cEmpAnt+"' "
cQry += " AND LEFT(F.M0_CODFIL,4) <> '"+cGrpOri+"' "
If !Empty(cSoGrupo)
    cQry += " AND LEFT(F.M0_CODFIL,4) = '"+cSoGrupo+"' "
EndIf
If lSoInclui
    cQry += " AND EXISTS ( "
    cQry += "    SELECT 1 FROM "+RetSQLName('SPJ')+" O (NOLOCK) "
    cQry += "    WHERE O.D_E_L_E_T_ = ' ' "
    cQry += "    AND O.PJ_FILIAL = '"+cGrpOri+"' "
    cQry += "    AND NOT EXISTS ( "
    cQry += "       SELECT 1 FROM "+RetSQLName('SPJ')+" D (NOLOCK) "
    cQry += "       WHERE D.D_E_L_E_T_ = ' ' "
    cQry += "       AND D.PJ_FILIAL = LEFT(F.M0_CODFIL,4) "
    cQry += "       AND D.PJ_TURNO = O.PJ_TURNO "
    cQry += "       AND D.PJ_SEMANA = O.PJ_SEMANA "
    cQry += "       AND D.PJ_DIA = O.PJ_DIA ) ) "
EndIf
cQry += " GROUP BY LEFT(F.M0_CODFIL,4) "
cQry += " ORDER BY 1 "

dbUseArea(.T., "TOPCONN", TcGenQry(,,cQry), cAlias, .F., .T.)
While (cAlias)->(!EOF())
    aaDD(aRet,AllTrim((cAlias)->GRUPO))
    (cAlias)->(dbSkip())
EndDo
(cAlias)->(dbCloseArea())
return aRet

//Copia os horarios para um grupo. Retorna {Dias incluidos, Dias corrigidos, {Motivos}}.
Static Function Grupo(cGrupo,aOrigem,aCampos,lSoInclui)
Local oDest   := LeDestino(cGrupo)
Local aTurnos := TurnosSR6(cGrupo)
Local aFalta  := {}
Local aProb   := {}
Local cFilSPJ := PadR(cGrupo,Len(SPJ->PJ_FILIAL))
Local nInc    := 0
Local nAlt    := 0
Local nX      := 0
Local nPos    := 0
Local nRec    := 0
Local lOk     := .T.
Local oErro   := Nil
Local bErro   := ErrorBlock({|oE| Break(oE)})

Begin Transaction
    Begin Sequence
        For nX := 1 to Len(aOrigem)
            nPos := 0
            If ValType(oDest[aOrigem[nX][1]]) == "N"
                nPos := oDest[aOrigem[nX][1]]
            EndIf
            If Ascan(aTurnos,{|x| x == aOrigem[nX][2]}) == 0
                //O turno precisa existir no cadastro de Turnos do destino
                If nPos == 0 .Or. !lSoInclui
                    If Ascan(aFalta,{|x| x == aOrigem[nX][2]}) == 0
                        aaDD(aFalta,aOrigem[nX][2])
                    EndIf
                EndIf
            ElseIf nPos == 0
                If Grava(0,cFilSPJ,aOrigem[nX][3],aCampos)
                    nInc++
                Else
                    lOk := .F.
                EndIf
            ElseIf !lSoInclui
                nRec := nPos
                If Diferente(nRec,aOrigem[nX][3],aCampos)
                    If Grava(nRec,cFilSPJ,aOrigem[nX][3],aCampos)
                        nAlt++
                    Else
                        lOk := .F.
                    EndIf
                EndIf
            EndIf
        Next nX
    Recover Using oErro
        lOk := .F.
        If ValType(oErro) == "O"
            aaDD(aProb,"Erro ao gravar: "+oErro:Description+". Nada foi alterado nesta filial.")
        EndIf
    End Sequence
    If !lOk
        DisarmTransaction()
    EndIf
End Transaction
ErrorBlock(bErro)
FreeObj(oDest)

If !lOk
    nInc := 0
    nAlt := 0
    If Len(aProb) == 0
        aaDD(aProb,"Horario em uso por outro usuario. Nada foi alterado nesta filial. Rode novamente.")
    EndIf
EndIf
For nX := 1 to Len(aFalta)
    aaDD(aProb,"Turno "+AllTrim(aFalta[nX])+" nao existe nesta filial. Replique antes os Turnos de Trabalho.")
Next nX
return {nInc,nAlt,aProb}

//Dias ja existentes no destino, para busca rapida: chave turno+semana+dia -> Recno
Static Function LeDestino(cGrupo)
Local oRet   := JsonObject():New()
Local cAlias := ""
Local cQry   := ""
Local oStmt  := Nil

cQry := " SELECT J.PJ_TURNO, J.PJ_SEMANA, J.PJ_DIA, J.R_E_C_N_O_ REC "
cQry += " FROM "+RetSQLName('SPJ')+" J (NOLOCK) "
cQry += " WHERE J.D_E_L_E_T_ = ' ' "
cQry += " AND J.PJ_FILIAL = ? "

oStmt := FWExecStatement():New(cQry)
oStmt:SetString(1,cGrupo)
cAlias := oStmt:OpenAlias()
While (cAlias)->(!EOF())
    oRet[PadR((cAlias)->PJ_TURNO,Len(SPJ->PJ_TURNO))+PadR((cAlias)->PJ_SEMANA,Len(SPJ->PJ_SEMANA))+PadR((cAlias)->PJ_DIA,Len(SPJ->PJ_DIA))] := (cAlias)->REC
    (cAlias)->(dbSkip())
EndDo
(cAlias)->(dbCloseArea())
oStmt:Destroy()
return oRet

//Turnos cadastrados no destino (Turnos de Trabalho).
Static Function TurnosSR6(cGrupo)
Local aRet   := {}
Local cAlias := ""
Local cQry   := ""
Local oStmt  := Nil

cQry := " SELECT T.R6_TURNO "
cQry += " FROM "+RetSQLName('SR6')+" T (NOLOCK) "
cQry += " WHERE T.D_E_L_E_T_ = ' ' "
cQry += " AND T.R6_FILIAL = ? "

oStmt := FWExecStatement():New(cQry)
oStmt:SetString(1,cGrupo)
cAlias := oStmt:OpenAlias()
While (cAlias)->(!EOF())
    aaDD(aRet,PadR((cAlias)->R6_TURNO,Len(SPJ->PJ_TURNO)))
    (cAlias)->(dbSkip())
EndDo
(cAlias)->(dbCloseArea())
oStmt:Destroy()
return aRet

//.T. se algum campo do dia no destino esta diferente da origem.
Static Function Diferente(nRec,aVal,aCampos)
Local lRet := .F.
Local nI   := 0

SPJ->(DbGoTo(nRec))
For nI := 1 to Len(aCampos)
    If !Igual(SPJ->(FieldGet(FieldPos(aCampos[nI]))),aVal[nI])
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

//Inclui (nRec = 0) ou corrige um dia no destino, igual a origem. Retorna .F. se nao conseguiu travar.
Static Function Grava(nRec,cFilSPJ,aVal,aCampos)
Local lInclui := nRec == 0
Local lRet    := .F.
Local nI      := 0

If !lInclui
    SPJ->(DbGoTo(nRec))
EndIf
If SPJ->(RecLock("SPJ",lInclui))
    SPJ->PJ_FILIAL := cFilSPJ
    For nI := 1 to Len(aCampos)
        SPJ->(FieldPut(FieldPos(aCampos[nI]),aVal[nI]))
    Next nI
    If SPJ->(FieldPos("PJ_XINTEGR")) > 0
        SPJ->PJ_XINTEGR := "N"
    EndIf
    SPJ->(MsUnlock())
    lRet := .T.
EndIf
return lRet

//Tira da fila os turnos replicados (origem).
Static Function TiraFila(cGrpOri,aTurnos)
Local cAlias := GetNextAlias()
Local cQry   := ""

cQry := " SELECT J.R_E_C_N_O_ REC "
cQry += " FROM "+RetSQLName('SPJ')+" J (NOLOCK) "
cQry += " WHERE J.D_E_L_E_T_ = ' ' "
cQry += " AND J.PJ_FILIAL = '"+cGrpOri+"' "
cQry += " AND J.PJ_XINTEGR = 'S' "

dbUseArea(.T., "TOPCONN", TcGenQry(,,cQry), cAlias, .F., .T.)
While (cAlias)->(!EOF())
    SPJ->(DbGoTo((cAlias)->REC))
    If Ascan(aTurnos,{|x| x == SPJ->PJ_TURNO}) > 0 .And. SPJ->(RecLock("SPJ",.F.))
        SPJ->PJ_XINTEGR := "N"
        SPJ->(MsUnlock())
    EndIf
    (cAlias)->(dbSkip())
EndDo
(cAlias)->(dbCloseArea())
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
