#include "totvs.ch"
#include "topconn.ch"

/*/{Protheus.doc} CIGPEP03
Replicador Nova Filial -> Verbas (SRV / GPEA040).
Uso: filial NOVA. Copia da origem (MV_FILREPL, ex.: 0001) todas as verbas para a filial.
Com a filial em branco: so as filiais que ainda nao tem nenhuma verba (filiais novas).
Com a filial informada: inclui as verbas que faltam somente nela.
Verba que ja existe no destino nao e alterada. Inclusao ou alteracao de verba no dia a dia e pelo
replicador Em fila.
A vigencia do eSocial (S-1010) e informada uma unica vez e vale para todas as verbas e filiais.
A gravacao e feita em segundo plano pelas funcoes do fonte CIGPEP04 (compilar junto; nao depende do CIGPEP02), com a
integracao com o TAF ativa: MV_RHTAF e MV_EFDAVIS nao sao alterados.
@type function
@author Tecsistem
@since 03/12/2026
/*/
User Function CIGPEP03()
Local cFilOri   := Left(AllTrim(SuperGetMV("MV_FILREPL",.F.,"0001")),4)
Local aFilial   := {}
Local cVigencia := ""
Local cSoGrupo  := ""

cVigencia := U_CIGPEP04("A",@cSoGrupo)
If !Empty(cVigencia)
    aFilial := BFilial(cFilOri,cSoGrupo)
    If Len(aFilial) == 0 .And. Empty(cSoGrupo)
        MsgInfo("Nenhuma filial nova (sem verbas cadastradas)."+Chr(13)+Chr(10)+;
                "Para incluir ou alterar uma verba nas filiais existentes, use o replicador Em fila.","Replicador de Verbas")
    ElseIf Len(aFilial) == 0
        MsgInfo("A filial "+cSoGrupo+" nao tem verba faltando.","Replicador de Verbas")
    Else
        Processa({||RunProc(aFilial,cVigencia,cFilOri)}, "Aguarde...", "Replicador de Verbas...",.F. )
    EndIf
EndIf
return

/*/{Protheus.doc} RunProc
Replica as verbas que faltam, um grupo de destino por vez, e mostra o resumo.
@type function
@author Tecsistem
@since 03/12/2026
@param aFilial, array, filiais de destino
@param cVigencia, character, vigencia AAAAMM
@param cFilOri, character, grupo de origem (4 posicoes)
@return logical, .T. se nao houve erro
/*/
Static Function RunProc(aFilial,cVigencia,cFilOri)
Local aVerbas := Replicar(cFilOri)
Local aTot    := {0,0,0,{},0}
Local aPorFil := {}
Local nX      := 0
Local cCRLF   := Chr(13)+Chr(10)
Local cMsgFim := ""

ProcRegua(Len(aFilial)*Max(1,Min(Len(aVerbas),50)))
aPorFil := U_CIGPEP04("C",aFilial,cVigencia,aVerbas,.T.)
For nX := 1 to Len(aPorFil)
    U_CIGPEP04("F",aTot,aPorFil[nX][2],Left(aPorFil[nX][1],4))
Next nX

cMsgFim := "Vigencia: "+Right(cVigencia,2)+"/"+Left(cVigencia,4)+cCRLF
cMsgFim += "Filiais de destino: "+cValToChar(Len(aFilial))+cCRLF
cMsgFim += U_CIGPEP04("G",aTot)
Aviso("Replicador de Verbas", cMsgFim, {"OK"}, 3)
return aTot[2]+aTot[5] == 0

//Verbas da origem: {Recno, Codigo}
Static Function Replicar(cFilOri)
Local aRet   := {}
Local cAlias := ""
Local cQry   := ""
Local oStmt  := Nil

cQry := " SELECT J.R_E_C_N_O_ REC, J.RV_COD "
cQry += " FROM "+RetSQLName('SRV')+" J (NOLOCK) "
cQry += " WHERE J.D_E_L_E_T_ = ' ' "
cQry += " AND J.RV_FILIAL = ? "
cQry += " ORDER BY J.RV_CODMSEG, J.RV_CODCOM_ "

oStmt := FWExecStatement():New(cQry)
oStmt:SetString(1,cFilOri)
cAlias := oStmt:OpenAlias()
While (cAlias)->(!EOF())
    aaDD(aRet,{(cAlias)->REC,(cAlias)->RV_COD})
    (cAlias)->(dbSkip())
EndDo
(cAlias)->(dbCloseArea())
oStmt:Destroy()
return aRet

//Filiais de destino (uma por grupo de 4 posicoes), menos a origem.
//Sem filial informada: so os grupos sem nenhuma verba (filiais novas).
//Com filial informada: o grupo dela, se tiver alguma verba da origem faltando.
Static Function BFilial(cFilOri,cSoGrupo)
Local aFilial := {}
Local cAlias  := GetNextAlias()
Local cQry    := ""

cQry := " SELECT "
cQry += "    MIN(F.M0_CODFIL) FILIAL "
cQry += " FROM SYS_COMPANY F (NOLOCK) "
cQry += " WHERE F.D_E_L_E_T_<>'*' "
cQry += " AND F.M0_CODIGO='"+cEmpAnt+"' "
cQry += " AND LEFT(F.M0_CODFIL,4)<>'"+left(cFilOri,4)+"' "
If Empty(cSoGrupo)
    cQry += " AND NOT EXISTS ( "
    cQry += "    SELECT 1 FROM "+RetSQLName('SRV')+" D (NOLOCK) "
    cQry += "    WHERE D.D_E_L_E_T_<>'*' "
    cQry += "    AND D.RV_FILIAL=LEFT(F.M0_CODFIL,4) ) "
Else
    cQry += " AND LEFT(F.M0_CODFIL,4)='"+cSoGrupo+"' "
    cQry += " AND EXISTS ( "
    cQry += "    SELECT 1 FROM "+RetSQLName('SRV')+" O (NOLOCK) "
    cQry += "    WHERE O.D_E_L_E_T_<>'*' "
    cQry += "    AND O.RV_FILIAL='"+left(cFilOri,4)+"' "
    cQry += "    AND NOT EXISTS ( "
    cQry += "       SELECT 1 FROM "+RetSQLName('SRV')+" D (NOLOCK) "
    cQry += "       WHERE D.D_E_L_E_T_<>'*' "
    cQry += "       AND D.RV_FILIAL=LEFT(F.M0_CODFIL,4) "
    cQry += "       AND D.RV_COD=O.RV_COD ) ) "
EndIf
cQry += " GROUP BY LEFT(F.M0_CODFIL,4) "

dbUseArea(.T., "TOPCONN", TcGenQry(,,cQry), cAlias, .F., .T.)
While (cAlias)->(!EOF())
    aaDD(aFilial,AllTrim((cAlias)->FILIAL))
    (cAlias)->(dbSkip())
EndDo
(cAlias)->(dbCloseArea())
return aFilial
