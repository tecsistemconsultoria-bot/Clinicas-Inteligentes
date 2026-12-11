#include "totvs.ch"

/*/{Protheus.doc} Aut4gp80
Replicador Nova Filial -> Turnos de Trabalho (SR6 / GPEA080).
Inclui no destino os turnos da filial de origem (MV_FILREPL, ex.: 0001) que ainda nao existem,
comparando pelo codigo do turno. Turno que ja existe nao e alterado: a alteracao e feita pelo
Aut3gp80 (Em fila). A gravacao usa as funcoes do Aut3gp80 (compilar os dois juntos).
@type function
@author Tecsistem
@since 07/12/2026
/*/
User Function Aut4gp80()
Local cGrpOri  := Left(AllTrim(SuperGetMV("MV_FILREPL",.F.,"0001")),4)
Local cSoGrupo := ""

If U_Aut3GP8P(@cSoGrupo)
    Processa({||U_Aut3GP8X(.T.,{},cSoGrupo,cGrpOri)}, "Aguarde...", "Replicador de Turnos...",.F. )
EndIf
return
