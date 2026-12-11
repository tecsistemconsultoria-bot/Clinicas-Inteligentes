#include "totvs.ch"

/*/{Protheus.doc} Aut4pn80
Replicador Nova Filial -> Horario de Trabalho (SPJ / tabela de horario padrao).
Inclui no destino os dias (turno + semana + dia) da filial de origem (MV_FILREPL, ex.: 0001) que
ainda nao existem. Dia que ja existe nao e alterado: a correcao e feita pelo Aut3pn80 (Em fila).
A gravacao usa as funcoes do Aut3pn80 (compilar os dois juntos).
@type function
@author Tecsistem
@since 07/12/2026
/*/
User Function Aut4pn80()
Local cGrpOri  := Left(AllTrim(SuperGetMV("MV_FILREPL",.F.,"0001")),4)
Local cSoGrupo := ""

If U_Aut3PN8P(@cSoGrupo)
    Processa({||U_Aut3PN8X(.T.,{},cSoGrupo,cGrpOri)}, "Aguarde...", "Replicador de Horarios...",.F. )
EndIf
return
