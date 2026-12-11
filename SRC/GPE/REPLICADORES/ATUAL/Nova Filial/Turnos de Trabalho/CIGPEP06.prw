#include "totvs.ch"

/*/{Protheus.doc} CIGPEP06
Replicador Nova Filial -> Turnos de Trabalho (SR6 / GPEA080).
Inclui no destino os turnos da filial de origem (MV_FILREPL, ex.: 0001) que ainda nao existem,
comparando pelo codigo do turno. Turno que ja existe nao e alterado: a alteracao e feita pelo
CIGPEP05 (Em fila). A rotina fica no CIGPEP05 (compilar os dois juntos).
@type function
@author Tecsistem
@since 07/12/2026
/*/
User Function CIGPEP06()

//A rotina esta no CIGPEP05 (mesma logica do Em fila, so incluindo o que falta)
U_CIGPEP05(.T.)
return
