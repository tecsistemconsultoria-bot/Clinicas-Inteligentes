#include "totvs.ch"

/*/{Protheus.doc} CIGPEP08
Replicador Nova Filial -> Horario de Trabalho (SPJ / tabela de horario padrao).
Inclui no destino os dias (turno + semana + dia) da filial de origem (MV_FILREPL, ex.: 0001) que
ainda nao existem. Dia que ja existe nao e alterado: a correcao e feita pelo CIGPEP07 (Em fila).
A rotina fica no CIGPEP07 (compilar os dois juntos).
@type function
@author Tecsistem
@since 07/12/2026
/*/
User Function CIGPEP08()

//A rotina esta no CIGPEP07 (mesma logica do Em fila, so incluindo o que falta)
U_CIGPEP07(.T.)
return
