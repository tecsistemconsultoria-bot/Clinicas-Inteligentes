#include "totvs.ch"
#include "fwmvcdef.ch"
#include "topconn.ch"

/*/{Protheus.doc} CIGPEP02
Replicador Em fila -> Verbas (SRV / GPEA040).
Le as verbas da origem (grupo do MV_FILREPL, ex.: 0001) marcadas com RV_XINTEGR='S' e replica para
todos os outros grupos de filial (a SRV e compartilhada por grupo de 4 posicoes).
A vigencia do eSocial (S-1010) e informada uma unica vez e vale para todas as verbas e filiais.
A gravacao e feita em segundo plano (fonte CIGPEP04), para o GPEA040 nao abrir a tela de vigencia a cada
verba. A integracao com o TAF continua ativa: MV_RHTAF e MV_EFDAVIS nao sao alterados.
A verba so sai da fila se ficou igual a origem em todos os grupos.
ATENCAO: usa as funcoes do fonte CIGPEP04 (compilar junto).
@type function
@author Tecsistem
@since 03/12/2026
/*/
User Function CIGPEP02()
Local cGrpOri   := Left(AllTrim(SuperGetMV("MV_FILREPL",.F.,"0001")),4)
Local aFila     := BuscaFila(cGrpOri)
Local cVigencia := ""
Local cSoGrupo  := ""

If Len(aFila) == 0
    MsgInfo("Nenhuma verba da filial "+cGrpOri+" esta marcada para replicar (campo Replicador = Sim).","Replicador de Verbas")
Else
    cVigencia := U_CIGPEP04("A",@cSoGrupo)
    If !Empty(cVigencia)
        Processa({||RunProc(aFila,cVigencia,cGrpOri,cSoGrupo)}, "Aguarde...", "Replicador de Verbas...",.F. )
    EndIf
EndIf
return

/*/{Protheus.doc} RunProc
Replica a fila, um grupo de destino por vez, e mostra o resumo.
@type function
@author Tecsistem
@since 03/12/2026
@param aFila, array, verbas: {Recno origem, Codigo}
@param cVigencia, character, vigencia AAAAMM
@param cGrpOri, character, grupo de origem (4 posicoes)
@param cSoGrupo, character, unico grupo a processar (vazio = todos)
@return logical, .T. se nao houve erro
/*/
Static Function RunProc(aFila,cVigencia,cGrpOri,cSoGrupo)
Local aGrupos := U_CIGPEP04("B",Grupos(cGrpOri),cSoGrupo)
Local aTot    := {0,0,0,{},0}
Local aRes    := {}
Local aPorFil := {}
Local aComErro:= {}
Local nG      := 0
Local nX      := 0
Local cCRLF   := Chr(13)+Chr(10)
Local cMsgFim := ""

ProcRegua(Len(aGrupos)*Max(1,Min(Len(aFila),50)))
aPorFil := U_CIGPEP04("C",aGrupos,cVigencia,aFila,.F.)
For nG := 1 to Len(aPorFil)
    aRes := aPorFil[nG][2]
    U_CIGPEP04("F",aTot,aRes,Left(aPorFil[nG][1],4))
    For nX := 1 to Len(aRes)
        If (aRes[nX][2] == 2 .Or. aRes[nX][2] == 4) .And. Ascan(aComErro,{|x| x == aRes[nX][1]}) == 0
            aaDD(aComErro,aRes[nX][1])
        EndIf
    Next nX
Next nG

//So tira da fila a verba igual a origem em todos os grupos. Teste em um grupo so nao tira da fila.
If Len(aGrupos) > 0 .And. Empty(cSoGrupo)
    DbSelectArea("SRV")
    For nX := 1 to Len(aFila)
        If Ascan(aComErro,{|x| x == aFila[nX][2]}) == 0
            MarcaN(aFila[nX][1])
        EndIf
    Next nX
EndIf

cMsgFim := "Vigencia: "+Right(cVigencia,2)+"/"+Left(cVigencia,4)+cCRLF
cMsgFim += "Verbas para replicar: "+cValToChar(Len(aFila))+cCRLF
cMsgFim += "Filiais de destino: "+cValToChar(Len(aGrupos))+cCRLF
cMsgFim += U_CIGPEP04("G",aTot)
If !Empty(cSoGrupo)
    cMsgFim += cCRLF+"Foi atualizada somente a filial "+cSoGrupo+". As verbas continuam na fila para as demais."+cCRLF
ElseIf Len(aComErro) > 0
    cMsgFim += cCRLF+"As verbas listadas acima continuam na fila."+cCRLF
EndIf
Aviso("Replicador de Verbas", cMsgFim, {"OK"}, 3)
return Len(aComErro) == 0

Static Function BuscaFila(cGrpOri)
Local aRet   := {}
Local cAlias := ""
Local cQry   := ""
Local oStmt  := Nil

cQry := " SELECT J.R_E_C_N_O_ REC, J.RV_COD "
cQry += " FROM "+RetSQLName('SRV')+" J (NOLOCK) "
cQry += " WHERE J.D_E_L_E_T_ = ' ' "
cQry += " AND J.RV_FILIAL = ? "
cQry += " AND J.RV_XINTEGR = 'S' "
cQry += " ORDER BY J.RV_CODMSEG, J.RV_CODCOM_, J.RV_COD "

oStmt := FWExecStatement():New(cQry)
oStmt:SetString(1,cGrpOri)
cAlias := oStmt:OpenAlias()
While (cAlias)->(!EOF())
    aaDD(aRet,{(cAlias)->REC,(cAlias)->RV_COD})
    (cAlias)->(dbSkip())
EndDo
(cAlias)->(dbCloseArea())
oStmt:Destroy()
return aRet

//Uma filial representante por grupo de 4 posicoes, exceto a origem.
Static Function Grupos(cGrpOri)
Local aRet   := {}
Local cAlias := GetNextAlias()
Local cQry   := ""

cQry := " SELECT MIN(F.M0_CODFIL) FILIAL "
cQry += " FROM SYS_COMPANY F (NOLOCK) "
cQry += " WHERE F.D_E_L_E_T_<>'*' "
cQry += " AND F.M0_CODIGO='01' "
cQry += " GROUP BY LEFT(F.M0_CODFIL,4) "
cQry += " ORDER BY 1 "

dbUseArea(.T., "TOPCONN", TcGenQry(,,cQry), cAlias, .F., .T.)
While (cAlias)->(!EOF())
    If !(Left((cAlias)->FILIAL,4) == cGrpOri)
        aaDD(aRet,AllTrim((cAlias)->FILIAL))
    EndIf
    (cAlias)->(dbSkip())
EndDo
(cAlias)->(dbCloseArea())
return aRet

//Recno da verba no grupo de destino (0 se nao existe).
//Tira a verba da fila: grava RV_XINTEGR='N' direto no registro (sem passar pelo GPEA040).
Static Function MarcaN(nRec)
If nRec > 0 .And. SRV->(FieldPos("RV_XINTEGR")) > 0
    SRV->(DbGoTo(nRec))
    If !(SRV->RV_XINTEGR == "N") .And. SRV->(RecLock("SRV",.F.))
        SRV->RV_XINTEGR := "N"
        SRV->(MsUnlock())
    EndIf
EndIf
return

