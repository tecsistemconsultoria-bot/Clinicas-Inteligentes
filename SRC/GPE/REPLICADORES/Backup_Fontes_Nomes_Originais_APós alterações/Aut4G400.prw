#include "totvs.ch"

/*/{Protheus.doc} Aut4G400
Replicador Nova Filial -> Periodos (RCH / GPEA400).
Uso: filial NOVA. Copia da filial de origem (MV_FILREPL, ex.: 0001 -> 000101) todos os periodos em
aberto, com todos os roteiros, incluindo so o que falta.
Com a filial em branco: so as filiais que ainda nao tem nenhum periodo (filiais novas).
Com a filial informada: inclui o que falta somente nela.
Periodo ja existente no destino nao e alterado: a correcao e feita pelo Aut3G400 (Em fila).
O processo precisa existir no destino. Usa as funcoes do Aut3G400 (compilar os dois juntos).
@type function
@author Tecsistem
@since 10/12/2026
/*/
User Function Aut4G400()
Local cFilOri   := U_Aut3G40O()
Local aPeriodos := U_Aut3G40A(cFilOri)
Local cSoGrupo  := ""

If Len(aPeriodos) == 0
    MsgInfo("A filial "+AllTrim(cFilOri)+" nao tem periodos em aberto para copiar.","Replicador de Periodos")
ElseIf U_Aut3G40P(@cSoGrupo)
    Processa({||U_Aut3G40X(.T.,aPeriodos,cSoGrupo,cFilOri)}, "Aguarde...", "Replicador de Periodos...",.F. )
EndIf
return
