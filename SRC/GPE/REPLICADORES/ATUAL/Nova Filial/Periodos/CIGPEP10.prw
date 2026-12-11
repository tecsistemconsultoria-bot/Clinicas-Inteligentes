#include "totvs.ch"

/*/{Protheus.doc} CIGPEP10
Replicador Nova Filial -> Periodos (RCH / GPEA400).
Uso: filial NOVA. Copia da filial de origem (MV_FILREPL, ex.: 0001 -> 000101) todos os periodos em
aberto, com todos os roteiros, incluindo so o que falta.
Com a filial em branco: so as filiais que ainda nao tem nenhum periodo (filiais novas).
Com a filial informada: inclui o que falta somente nela.
Periodo ja existente no destino nao e alterado: a correcao e feita pelo CIGPEP09 (Em fila).
O processo precisa existir no destino. A rotina fica no CIGPEP09 (compilar os dois juntos).
@type function
@author Tecsistem
@since 10/12/2026
/*/
User Function CIGPEP10()

//A rotina esta no CIGPEP09 (mesma logica do Em fila, so incluindo o que falta)
U_CIGPEP09(.T.)
return
