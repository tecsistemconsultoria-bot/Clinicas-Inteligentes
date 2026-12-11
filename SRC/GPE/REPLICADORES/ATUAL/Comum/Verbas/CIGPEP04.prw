#include "totvs.ch"
#include "fwmvcdef.ch"
#include "topconn.ch"

/*/{Protheus.doc} CIGPEP04
Funcoes comuns dos replicadores de Verbas (SRV / GPEA040): tela de vigencia e filial, gravacao em
segundo plano, conferencia com a origem e resumo. Usado pelo CIGPEP03 (Nova Filial) e pelo
CIGPEP02 novo (Em fila). Compilar junto com eles.
A vigencia do eSocial (S-1010) e informada uma unica vez e vale para todas as verbas e filiais. A
gravacao e feita em segundo plano (VbJob), para o GPEA040 nao abrir a tela de vigencia a cada
verba. A integracao com o TAF continua ativa.
@type function
@author Tecsistem
@since 07/12/2026
/*/

/*/{Protheus.doc} CIGPEP04
Ponto de entrada unico das funcoes comuns de Verbas (o Protheus so diferencia os 10 primeiros
caracteres do nome da funcao, entao as funcoes internas nao podem ser User Function).
Chamado pelo CIGPEP02 e CIGPEP03 e pelos processos em segundo plano (StartJob).
@type function
@author Tecsistem
@since 11/12/2026
@param cAcao, character, A=vigencia e filial, B=filtro de filial, C=lote de filiais, D=uma filial,
       E=controle do segundo plano, F=totais, G=texto do resumo, H=gravacao em segundo plano
@param xP1, variant, parametros da acao (ver cada funcao interna)
@return variant, retorno da funcao interna
/*/
User Function CIGPEP04(cAcao,xP1,xP2,xP3,xP4,xP5)
Local xRet := Nil

If cAcao == "A"
    xRet := VbVig(@xP1)
ElseIf cAcao == "B"
    xRet := VbFil(xP1,xP2)
ElseIf cAcao == "C"
    xRet := VbLot(xP1,xP2,xP3,xP4)
ElseIf cAcao == "D"
    xRet := VbExe(xP1,xP2,xP3,xP4)
ElseIf cAcao == "E"
    VbWrp(xP1,xP2,xP3,xP4,xP5)
ElseIf cAcao == "F"
    VbAcu(xP1,xP2,xP3)
ElseIf cAcao == "G"
    xRet := VbSum(xP1)
ElseIf cAcao == "H"
    xRet := VbJob(xP1,xP2,xP3,xP4,xP5)
EndIf
return xRet


/*/{Protheus.doc} VbVig
Pede a vigencia (AAAAMM) uma unica vez e, para teste, um unico grupo de destino.
@type function
@author Tecsistem
@since 03/12/2026
@param cSoGrupo, character, por referencia: grupo informado (4 posicoes) ou vazio = todos
@return character, vigencia AAAAMM ou vazio se cancelou
/*/
Static Function VbVig(cSoGrupo)
Local aPergs    := {}
Local aResp     := {}
Local cVigencia := Left(DToS(dDataBase),6)
Local cGrupo    := Space(6)
Local cRet      := ""
Local lContinua := .T.

While lContinua
    aPergs := {{1,"Vigencia eSocial (AAAAMM)",cVigencia,"999999","","","",50,.T.}}
    aaDD(aPergs,{1,"Somente a filial (vazio = todas)",cGrupo,"@!","","","",50,.F.})
    aResp  := {}
    If ParamBox(aPergs,"Replicador de Verbas - vale para todas as filiais",@aResp,,,,,,,,.F.,.F.)
        cVigencia := PadR(AllTrim(cValToChar(aResp[1])),6)
        cGrupo    := PadR(AllTrim(cValToChar(aResp[2])),6)
        If Len(AllTrim(cVigencia)) < 6 .Or. Empty(SToD(cVigencia+"01"))
            MsgAlert("Informe ano e mes validos. Exemplo: 202612.","Replicador de Verbas")
        ElseIf !Empty(cGrupo) .And. Len(AllTrim(cGrupo)) < 4
            MsgAlert("Informe ao menos as 4 primeiras posicoes da filial. Exemplo: 0002.","Replicador de Verbas")
        Else
            cRet      := cVigencia
            cSoGrupo  := AllTrim(Left(cGrupo,4))
            lContinua := .F.
        EndIf
    Else
        lContinua := .F.
    EndIf
EndDo
return cRet

/*/{Protheus.doc} VbFil
Filtra a lista de filiais de destino pelo grupo informado.
@type function
@author Tecsistem
@since 03/12/2026
@param aLista, array, filiais de destino
@param cSoGrupo, character, grupo (4 posicoes) ou vazio = todos
@return array, filiais a processar
/*/
Static Function VbFil(aLista,cSoGrupo)
Local aRet := {}
Local nX   := 0

For nX := 1 to Len(aLista)
    If Empty(cSoGrupo) .Or. Left(aLista[nX],4) == cSoGrupo
        aaDD(aRet,aLista[nX])
    EndIf
Next nX
return aRet

/*/{Protheus.doc} VbLot
Replica as verbas em varias filiais. Cada sessao em segundo plano atende ate 25 filiais (trocando a
filial por dentro), em vez de abrir uma sessao por filial. Se uma sessao cair, as filiais dela sao
refeitas uma a uma.
@type function
@author Tecsistem
@since 07/12/2026
@param aFiliais, array, filiais de destino (uma por grupo)
@param cVigencia, character, vigencia AAAAMM
@param aItens, array, verbas: {Recno origem, Codigo}
@param lSoInclui, logical, .T. = nao altera verba que ja existe no destino
@return array, por filial: {Filial, resultado como o da VbExe}
/*/
Static Function VbLot(aFiliais,cVigencia,aItens,lSoInclui)
Local aRet   := {}
Local aLote  := {}
Local aRes   := {}
Local nX     := 0
Local nY     := 0

For nX := 1 to Len(aFiliais)
    aaDD(aLote,aFiliais[nX])
    If Len(aLote) == 25 .Or. nX == Len(aFiliais)
        aRes := ChamaJob(aLote,cVigencia,aItens,lSoInclui,nX-Len(aLote),Len(aFiliais))
        If Len(aRes) == 0
            //A sessao caiu: refaz as filiais deste lote uma a uma
            For nY := 1 to Len(aLote)
                IncProc("Filial "+Left(aLote[nY],4)+": conferindo")
                ProcessMessages()
                aaDD(aRet,{aLote[nY],VbExe(aLote[nY],cVigencia,aItens,lSoInclui)})
            Next nY
        Else
            For nY := 1 to Len(aRes)
                aaDD(aRet,aRes[nY])
            Next nY
        EndIf
        aLote := {}
    EndIf
Next nX
return aRet

/*/{Protheus.doc} VbExe
Replica as verbas em uma filial, em uma sessao propria. Se a sessao cair, tenta uma verba por vez.
@type function
@author Tecsistem
@since 03/12/2026
@param cFilDest, character, filial de destino (ex.: 036301)
@param cVigencia, character, vigencia AAAAMM
@param aItens, array, verbas: {Recno origem, Codigo}
@param lSoInclui, logical, .T. = nao altera verba que ja existe no destino
@return array, {Codigo, Status (0=ja existia, 1=gravou, 2=erro, 3=ja estava igual, 4=gravou com pendencia), Erro}
/*/
Static Function VbExe(cFilDest,cVigencia,aItens,lSoInclui)
Local aJob := ChamaJob({cFilDest},cVigencia,aItens,lSoInclui,0,1)
Local aRet := {}
Local aUm  := {}
Local nX   := 0

If Len(aJob) == 1
    aRet := aJob[1][2]
ElseIf Len(aItens) > 1
    //A sessao caiu: tenta uma verba por vez, assim um problema em uma verba nao impede as outras
    For nX := 1 to Len(aItens)
        aUm := ChamaJob({cFilDest},cVigencia,{aItens[nX]},lSoInclui,0,1)
        If Len(aUm) == 1
            aaDD(aRet,aUm[1][2][1])
        Else
            aaDD(aRet,{aItens[nX][2],2,"A atualizacao foi interrompida nesta verba. Rode novamente. Se continuar, envie esta tela ao suporte."})
        EndIf
    Next nX
Else
    aaDD(aRet,{aItens[1][2],2,"A atualizacao foi interrompida nesta verba. Rode novamente. Se continuar, envie esta tela ao suporte."})
EndIf
return aRet

//Executa a gravacao de um lote de filiais em uma sessao sem tela e aguarda, mostrando o andamento.
//Retorna por filial {Filial, resultado por verba}; vazio se a sessao caiu.
Static Function ChamaJob(aFils,cVigencia,aItens,lSoInclui,nAntes,nTotal)
Local aRet   := {}
Local aParte := {}
Local cChave := "CIGP04_"+AllTrim(aFils[1])
Local cAnda  := ""
Local cUltim := ""
Local nX     := 0
Local nY     := 0
Local nEsper := 0
Local nFil   := 0
Local nAtual := 0
Local nUltim := -1
Local nUltF  := 0
Local nSalto := Max(1,Int(Len(aItens)/50))
Local aAnda  := {}

PutGlbValue(cChave,"inicio")
PutGlbValue(cChave+"E","")
PutGlbValue(cChave+"P","")
PutGlbValue(cChave+"F","")
StartJob("U_CIGPEP04",GetEnvServer(),.F.,"E",cEmpAnt,aFils,cVigencia,aItens,lSoInclui)

//Espera terminar. F: ""=nao iniciou, "0"=rodando, "1"=terminou. P: filial;passo;verba
While !(GetGlbValue(cChave+"F") == "1") .And. nEsper < 240
    Sleep(300)
    If Empty(GetGlbValue(cChave+"F"))
        nEsper++
    EndIf
    cAnda := GetGlbValue(cChave+"P")
    If !Empty(cAnda) .And. !(cAnda == cUltim)
        cUltim := cAnda
        aAnda  := StrTokArr(cAnda,";")
        nFil   := Val(aAnda[1])
        nAtual := Val(aAnda[3])
        If nFil <> nUltF .Or. nAtual < nUltim .Or. nAtual-nUltim >= nSalto
            If nFil <> nUltF
                nUltim := -1
            EndIf
            nUltF  := nFil
            nUltim := nAtual
            If Len(aItens) == 1
                IncProc("Filial "+Left(aFils[nFil],4)+" ("+cValToChar(nAntes+nFil)+" de "+cValToChar(nTotal)+")")
            ElseIf aAnda[2] == "1"
                IncProc("Filial "+Left(aFils[nFil],4)+" ("+cValToChar(nAntes+nFil)+" de "+cValToChar(nTotal)+") - verba "+cValToChar(nAtual)+" de "+cValToChar(Len(aItens)))
            Else
                IncProc("Filial "+Left(aFils[nFil],4)+" ("+cValToChar(nAntes+nFil)+" de "+cValToChar(nTotal)+") - revisando pendencias: "+cValToChar(nAtual)+" de "+cValToChar(Len(aItens)))
            EndIf
            ProcessMessages()
        EndIf
    EndIf
EndDo

If GetGlbValue(cChave+"F") == "1" .And. GetGlbValue(cChave+"S") == "OK"
    For nX := 1 to Val(GetGlbValue(cChave+"N"))
        aParte := {}
        GetGlbVars(cChave+"R"+cValToChar(nX),@aParte)
        ClearGlbValue(cChave+"R"+cValToChar(nX))
        aaDD(aRet,aParte)
    Next nX
    //Confere se voltou tudo: uma linha por filial e uma por verba
    For nX := 1 to Len(aRet)
        If !(ValType(aRet[nX]) == "A" .And. Len(aRet[nX]) == 2 .And. Len(aRet[nX][2]) == Len(aItens))
            aRet := {}
            Exit
        EndIf
    Next nX
    If Len(aRet) <> Len(aFils)
        aRet := {}
    EndIf
ElseIf GetGlbValue(cChave+"F") == "1" .And. Left(GetGlbValue(cChave+"S"),2) == "NA"
    //A sessao abriu mas recusou (ex.: filial nao acessivel): devolve o motivo em todas as verbas
    For nX := 1 to Len(aFils)
        aParte := {}
        For nY := 1 to Len(aItens)
            aaDD(aParte,{aItens[nY][2],2,SubStr(GetGlbValue(cChave+"S"),3)})
        Next nY
        aaDD(aRet,{aFils[nX],aParte})
    Next nX
ElseIf nEsper >= 240
    For nX := 1 to Len(aFils)
        aParte := {}
        For nY := 1 to Len(aItens)
            aaDD(aParte,{aItens[nY][2],2,"A atualizacao nao comecou. Tente novamente mais tarde."})
        Next nY
        aaDD(aRet,{aFils[nX],aParte})
    Next nX
EndIf
ClearGlbValue(cChave)
ClearGlbValue(cChave+"E")
ClearGlbValue(cChave+"P")
ClearGlbValue(cChave+"F")
ClearGlbValue(cChave+"S")
ClearGlbValue(cChave+"N")
return aRet

/*/{Protheus.doc} VbWrp
Chama a gravacao (VbJob), espera e publica o resultado para a tela. Se a gravacao cair, esta
funcao continua viva e avisa. Nao chamar pelo menu.
@type function
@author Tecsistem
@since 03/12/2026
@param cEmpJob, character, empresa
@param aFils, array, filiais de destino do lote
@param cVigencia, character, vigencia AAAAMM
@param aItens, array, verbas: {Recno origem, Codigo}
@param lSoInclui, logical, .T. = nao altera verba que ja existe no destino
/*/
Static Function VbWrp(cEmpJob,aFils,cVigencia,aItens,lSoInclui)
Local cChave := "CIGP04_"+AllTrim(aFils[1])
Local cSitua := "CAIU"
Local nX     := 0
Local xJob   := Nil

PutGlbValue(cChave+"S","")
PutGlbValue(cChave+"N","0")
PutGlbValue(cChave+"F","0")
xJob := StartJob("U_CIGPEP04",GetEnvServer(),.T.,"H",cEmpJob,aFils,cVigencia,aItens,lSoInclui)
If ValType(xJob) == "A" .And. Len(xJob) == 2
    If xJob[1]
        cSitua := "OK"
        //Uma parte por filial: {Filial, resultado por verba}
        For nX := 1 to Len(xJob[2])
            PutGlbVars(cChave+"R"+cValToChar(nX),xJob[2][nX])
        Next nX
        PutGlbValue(cChave+"N",cValToChar(Len(xJob[2])))
    Else
        cSitua := "NA"+xJob[2]
    EndIf
EndIf
PutGlbValue(cChave+"S",cSitua)
PutGlbValue(cChave+"F","1")
return

/*/{Protheus.doc} VbAcu
Soma o resultado de um grupo nos totais do resumo.
@type function
@author Tecsistem
@since 03/12/2026
@param aTot, array, {Gravadas, Com erro, Ja iguais, Mensagens, Com pendencia}
@param aRes, array, retorno da VbExe
@param cGrupo, character, grupo de destino
/*/
Static Function VbAcu(aTot,aRes,cGrupo)
Local nX     := 0
Local nPos   := 0
Local cChave := ""
Local cVerba := ""

For nX := 1 to Len(aRes)
    If aRes[nX][2] == 2 .Or. aRes[nX][2] == 4
        If aRes[nX][2] == 2
            aTot[2]++
        Else
            aTot[5]++
        EndIf
        cChave := Left(aRes[nX][3],600)
        nPos   := Ascan(aTot[4],{|x| x[1] == cChave .And. x[4] == aRes[nX][2]})
        If nPos == 0
            aaDD(aTot[4],{cChave,{},{},aRes[nX][2]})
            nPos := Len(aTot[4])
        EndIf
        cVerba := AllTrim(aRes[nX][1])
        If Ascan(aTot[4][nPos][2],{|x| x == cVerba}) == 0
            aaDD(aTot[4][nPos][2],cVerba)
        EndIf
        If Ascan(aTot[4][nPos][3],{|x| x == cGrupo}) == 0
            aaDD(aTot[4][nPos][3],cGrupo)
        EndIf
    ElseIf aRes[nX][2] == 1
        aTot[1]++
    ElseIf aRes[nX][2] == 3
        aTot[3]++
    EndIf
Next nX
return

/*/{Protheus.doc} VbSum
Monta o texto do resumo final.
@type function
@author Tecsistem
@since 03/12/2026
@param aTot, array, totais montados pela VbAcu
@return character, texto do resumo
/*/
Static Function VbSum(aTot)
Local cCRLF := Chr(13)+Chr(10)
Local cRet  := ""

cRet := "Atualizadas com sucesso: "+cValToChar(aTot[1])+cCRLF
cRet += "Ja estavam corretas: "+cValToChar(aTot[3])+cCRLF
cRet += "Atualizadas com pendencia: "+cValToChar(aTot[5])+cCRLF
cRet += "Nao atualizadas: "+cValToChar(aTot[2])+cCRLF
//Primeiro as que nao foram atualizadas, depois as pendencias
cRet += ListaSit(aTot[4],2,"NAO ATUALIZADAS",30)
cRet += ListaSit(aTot[4],4,"ATUALIZADAS COM PENDENCIA",15)
return cRet

//Texto de uma situacao (2=nao atualizada, 4=com pendencia), juntando as verbas do mesmo motivo.
Static Function ListaSit(aSit,nStatus,cTitulo,nMax)
Local cCRLF := Chr(13)+Chr(10)
Local cRet  := ""
Local nX    := 0
Local nQtd  := 0

For nX := 1 to Len(aSit)
    If aSit[nX][4] == nStatus
        nQtd++
        If nQtd == 1
            cRet += cCRLF+cTitulo+cCRLF
        EndIf
        If nQtd <= nMax
            cRet += cCRLF+aSit[nX][1]+cCRLF
            cRet += "Verbas ("+cValToChar(Len(aSit[nX][2]))+"): "+Juntar(aSit[nX][2],25)+cCRLF
            cRet += "Filiais ("+cValToChar(Len(aSit[nX][3]))+"): "+Juntar(aSit[nX][3],25)+cCRLF
        EndIf
    EndIf
Next nX
If nQtd > nMax
    cRet += cCRLF+"Existem mais "+cValToChar(nQtd-nMax)+" motivos nao listados."+cCRLF
EndIf
return cRet

//Junta os codigos separados por virgula, ate nMax.
Static Function Juntar(aCod,nMax)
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

/*/{Protheus.doc} VbJob
Grava as verbas de um lote de filiais em segundo plano (sem tela), abrindo o ambiente uma unica vez
e trocando a filial por dentro. Nao chamar pelo menu.
Sem tela (IsBlind) o GPEA040 nao pede a vigencia e usa o mes da dDataBase deste processo.
Em cada filial a lista e percorrida ate 10 vezes: uma verba pode depender de outra que ainda sera
incluida. So e considerada gravada a verba que, relida do banco, esta igual a origem.
@type function
@author Tecsistem
@since 07/12/2026
@param cEmpJob, character, empresa
@param aFils, array, filiais de destino do lote (uma por grupo)
@param cVigencia, character, vigencia AAAAMM
@param aItens, array, verbas: {Recno origem, Codigo}
@param lSoInclui, logical, .T. = nao altera verba que ja existe no destino
@return array, {Ambiente aberto, por filial {Filial, resultado por verba} ou mensagem de erro}
/*/
Static Function VbJob(cEmpJob,aFils,cVigencia,aItens,lSoInclui)
Local aRet     := {}
Local aCampos  := {}
Local aPorFil  := {}
Local cErro    := ""
Local nF       := 0
Local bErroOri := Nil
Local oErro    := Nil
Private aRotina        := {}
Private oModel         := Nil
Private lMsErroAuto    := .F.
Private lMsHelpAuto    := .T.
Private lAutoErrNoFile := .T.
Private dDtNat         := Date() //usada pelo GPEA040 (normalmente criada pela tela)
Private nPasso         := 0
Private nFilJob        := 0
Private cChvJob        := "CIGP04_"+AllTrim(aFils[1])

Passo("abrir ambiente")
RpcSetType(3)
If RpcSetEnv(cEmpJob,aFils[1],,,"GPE")
    dDataBase := SToD(cVigencia+"01")
    bErroOri  := ErrorBlock({|oE| GuardaErro(oE), Break(oE)})
    Passo("preparar")
    Begin Sequence
        aRotina := MenuDef()
        DbSelectArea("SRV")
        SRV->(DbSetOrder(1))
        aCampos := CamposSRV()
        PreparaVer(aItens)
    Recover Using oErro
        cErro := MsgErro(oErro)
    End Sequence

    If Empty(cErro)
        For nF := 1 to Len(aFils)
            nFilJob := nF
            aaDD(aPorFil,{aFils[nF],UmaFilial(aFils[nF],aItens,aCampos,lSoInclui)})
        Next nF
        aRet := {.T.,aPorFil}
        Passo("fim das verbas")
    Else
        aRet := {.F.,cErro}
    EndIf
    ErrorBlock(bErroOri)
    RpcClearEnv()
Else
    aRet := {.F.,"Nao foi possivel acessar esta filial. Rode novamente mais tarde."}
EndIf
return aRet

//Grava as verbas em uma filial do lote: troca a filial da sessao e confere antes de gravar.
//Retorna o resultado por verba: {Codigo, Status, Erro}.
Static Function UmaFilial(cFil,aItens,aCampos,lSoInclui)
Local aRes     := {}
Local aEst     := {}
Local aUm      := {}
Local cGrupo   := Left(cFil,4)
Local cRetrato := ""
Local nX       := 0
Local nPend    := 0

cFilAnt := cFil
SM0->(DbSeek(cEmpAnt+cFil))
nPasso := 0
If !(AllTrim(xFilial("SRV")) == cGrupo)
    For nX := 1 to Len(aItens)
        aaDD(aRes,{aItens[nX][2],2,"Por seguranca, nada foi alterado: a filial aberta nao era a esperada."})
    Next nX
Else
    //Status -1 = ainda nao processada
    For nX := 1 to Len(aItens)
        aaDD(aRes,{aItens[nX][2],-1,""})
        aaDD(aEst,{{},{}})
        If lSoInclui .And. RecDest(cGrupo,aItens[nX][2]) > 0
            aRes[nX][2] := 0
        EndIf
    Next nX
    PutGlbValue(cChvJob+"P",cValToChar(nFilJob)+";1;0")
    nPend := Pendencias(aRes)
    While nPend > 0 .And. nPasso < 10 .And. !(AssinPend(aRes) == cRetrato)
        nPasso++
        cRetrato := AssinPend(aRes)
        For nX := 1 to Len(aItens)
            If aRes[nX][2] == -1 .Or. aRes[nX][2] == 2 .Or. aRes[nX][2] == 4
                PutGlbValue(cChvJob+"P",cValToChar(nFilJob)+";"+cValToChar(nPasso)+";"+cValToChar(nX))
                aUm := TrataVerba(aItens[nX],aCampos,cGrupo,aEst[nX])
                //Ja gravada em parte num passo anterior: continua sendo pendencia.
                If aRes[nX][2] == 4 .And. aUm[2] == 2
                    aUm[2] := 4
                EndIf
                aRes[nX] := aUm
            EndIf
        Next nX
        nPend := Pendencias(aRes)
    EndDo
EndIf
return aRes

//O GPEA040 so carrega a versao do eSocial quando a tela padrao e aberta ou na validacao final. Sem
//isso, os codigos de incidencia sao validados por uma tabela antiga e os validos sao recusados.
//Aqui a validacao final e chamada sobre uma verba SEM alteracao (nao envia nada ao TAF) e qualquer
//gravacao feita por ela (log RJ8) e desfeita.
Static Function PreparaVer(aItens)
Local oErro := Nil

Passo("versao do eSocial")
Begin Transaction
    Begin Sequence
        SRV->(DbGoTo(aItens[1][1]))
        oModel := FwLoadModel("GPEA040")
        oModel:SetOperation(MODEL_OPERATION_UPDATE)
        If oModel:Activate()
            Gpea040TudOk(oModel)
        EndIf
    Recover Using oErro
        FWLogMsg("WARN", , "GPE", "CIGPEP02", , , "Preparo da versao do eSocial: "+MsgErro(oErro), , , )
    End Sequence
    DisarmTransaction()
End Transaction
FechaMdl()
lMsErroAuto := .F.
DbSelectArea("SRV")
return

//Quantidade de verbas ainda nao processadas ou com erro.
Static Function Pendencias(aRes)
Local nRet := 0
Local nX   := 0

For nX := 1 to Len(aRes)
    If aRes[nX][2] == -1 .Or. aRes[nX][2] == 2 .Or. aRes[nX][2] == 4
        nRet++
    EndIf
Next nX
return nRet

//Retrato das pendencias: se nao muda de um passo para o outro, nao adianta tentar de novo.
Static Function AssinPend(aRes)
Local cRet := ""
Local nX   := 0

For nX := 1 to Len(aRes)
    If aRes[nX][2] == -1 .Or. aRes[nX][2] == 2 .Or. aRes[nX][2] == 4
        cRet += aRes[nX][1]+cValToChar(aRes[nX][2])+Left(aRes[nX][3],200)
    EndIf
Next nX
return cRet

//Grava uma verba com protecao de transacao. Erro de execucao desfaz a gravacao desta verba.
//Retorna {Codigo, Status, Erro}.
Static Function TrataVerba(aItem,aCampos,cGrupo,aEst)
Local cErro   := ""
Local cMotivo := ""
Local nStatus := 2
Local lGrava  := .F.
Local oErro   := Nil

Begin Transaction
    Begin Sequence
        nStatus := GravaSRV(aItem,aCampos,cGrupo,@cErro,@lGrava,aEst)
    Recover Using oErro
        nStatus := 2
        lGrava  := .F.
        cErro   := MsgErro(oErro)
    End Sequence
    If nStatus == 2 .And. !lGrava
        DisarmTransaction()
    EndIf
End Transaction
//Se a rotina padrao cancelar a transacao por dentro, a execucao pode vir direto para ca, sem motivo.
If nStatus == 2 .And. Empty(cErro)
    cErro := "O Protheus cancelou a gravacao"
    If ValType(oModel) == "O"
        cMotivo := TextoMvc(oModel:GetErrorMessage())
    EndIf
    If Empty(cMotivo)
        cErro += " sem informar o motivo. Inclua esta verba pela tela de Verbas da filial para ver a mensagem"
    Else
        cErro += ": "+cMotivo
    EndIf
    cErro += " (etapa: "+Left(GetGlbValue(cChvJob),6)+")."
EndIf
Passo("fechar verba "+aItem[2])
FechaMdl()
return {aItem[2],nStatus,cErro}

//Guarda em que ponto o segundo plano esta, para aparecer na tela se ele parar.
Static Function Passo(cTexto)
PutGlbValue(cChvJob,cTexto)
return

//Guarda o ultimo erro, com fonte e linha, para aparecer na tela se o segundo plano parar.
Static Function GuardaErro(oErro)
PutGlbValue(cChvJob+"E",MsgErro(oErro))
return

//Fecha o modelo. Falha ao fechar nao pode derrubar o segundo plano.
Static Function FechaMdl()
Local oErro := Nil

Begin Sequence
    If ValType(oModel) == "O"
        oModel:Destroy()
    EndIf
    FreeUsedCode()
Recover Using oErro
    FWLogMsg("WARN", , "GPE", "CIGPEP02", , , "Fechar modelo: "+MsgErro(oErro), , , )
End Sequence
oModel := Nil
return

//Texto do erro de execucao.
Static Function MsgErro(oErro)
Local cRet := "Erro nao identificado."

If ValType(oErro) == "O"
    cRet := "Erro: "+oErro:Description+" | "+Left(StrTran(StrTran(oErro:ErrorStack,Chr(13),""),Chr(10)," "),250)
EndIf
return cRet

//Verbas da origem marcadas para integracao: {Recno, Codigo}
Static Function RecDest(cFilGrp,cCod)
Local nRet   := 0
Local cAlias := ""
Local cQry   := ""
Local oStmt  := Nil

cQry := " SELECT J.R_E_C_N_O_ REC "
cQry += " FROM "+RetSQLName('SRV')+" J (NOLOCK) "
cQry += " WHERE J.D_E_L_E_T_ = ' ' "
cQry += " AND J.RV_FILIAL = ? "
cQry += " AND J.RV_COD = ? "

oStmt := FWExecStatement():New(cQry)
oStmt:SetString(1,cFilGrp)
oStmt:SetString(2,cCod)
cAlias := oStmt:OpenAlias()
If (cAlias)->(!EOF())
    nRet := (cAlias)->REC
EndIf
(cAlias)->(dbCloseArea())
oStmt:Destroy()
return nRet

//Campos da SRV que serao copiados: todos os campos reais da tabela que existem no modelo do
//GPEA040, exceto a filial, o codigo (tratado a parte) e o controle da fila.
Static Function CamposSRV()
Local aRet    := {}
Local aStru   := SRV->(DbStruct())
Local aIgnora := {"RV_FILIAL","RV_COD","RV_XINTEGR","RV_USERLGI","RV_USERLGA"}
Local oMdl    := FwLoadModel("GPEA040")
Local oStru   := oMdl:GetModel("SRVMASTER"):GetStruct()
Local cCampo  := ""
Local nI      := 0

For nI := 1 to Len(aStru)
    cCampo := AllTrim(aStru[nI][1])
    If Ascan(aIgnora,{|x| x == cCampo}) == 0
        If oStru:HasField(cCampo)
            aaDD(aRet,cCampo)
        Else
            FWLogMsg("INFO", , "GPE", "CIGPEP02", , , "Campo fora do modelo GPEA040, nao copiado: "+cCampo, , , )
        EndIf
    EndIf
Next nI
oMdl:Destroy()
oMdl := Nil
return aRet

//Valores esperados no destino: {Campo, Valor}, lidos do registro de origem.
Static Function Esperado(aItem,aCampos,cErro)
Local aRet   := {}
Local cCampo := ""
Local xValor := Nil
Local nI     := 0

SRV->(DbGoTo(aItem[1]))
If SRV->(Eof()) .Or. SRV->(Deleted()) .Or. !(SRV->RV_COD == aItem[2])
    cErro := "Por seguranca, nada foi alterado: a verba nao foi localizada na filial de origem."
Else
    For nI := 1 to Len(aCampos)
        cCampo := aCampos[nI]
        xValor := SRV->(FieldGet(FieldPos(cCampo)))
        //Valores padrao exigidos pelo GPEA040 quando vazios ou incoerentes na origem
        If cCampo == "RV_REFPLR" .And. Empty(xValor)
            xValor := "N"
        ElseIf cCampo == "RV_TCMARG" .And. Empty(xValor)
            xValor := "2"
        ElseIf cCampo == "RV_IMPRIPD" .And. !(SRV->RV_TIPOCOD $ "3/4") .And. !Empty(xValor)
            xValor := "1"
        EndIf
        aaDD(aRet,{cCampo,xValor})
    Next nI
EndIf
return aRet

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

//Campos do registro de destino (lidos do banco) diferentes do esperado.
Static Function DifBanco(aEsper,nRecDest)
Local aRet := {}
Local nI   := 0

SRV->(DbGoTo(nRecDest))
For nI := 1 to Len(aEsper)
    If !Igual(SRV->(FieldGet(FieldPos(aEsper[nI][1]))),aEsper[nI][2])
        aaDD(aRet,aEsper[nI][1])
    EndIf
Next nI
return aRet

//Coloca no modelo so os campos diferentes do esperado, menos os de aPula. Duas passadas, porque um
//gatilho ou bloqueio pode depender de outro campo. Para na primeira recusa, pois o modelo fica com
//erro e nao grava mais. Retorna {Campo recusado, Motivo} ou vazio.
Static Function PreencheMdl(oSub,aEsper,aPula,aBloq,lMudou)
Local aRet   := {}
Local cCampo := ""
Local nVez   := 0
Local nI     := 0

lMudou := .F.
For nVez := 1 to 2
    aBloq := {}
    For nI := 1 to Len(aEsper)
        cCampo := aEsper[nI][1]
        If Len(aRet) == 0 .And. Ascan(aPula,{|x| x[1] == cCampo}) == 0 .And. !Igual(oSub:GetValue(cCampo),aEsper[nI][2])
            Passo("campo "+cCampo+" (tentativa "+cValToChar(nPasso)+")")
            If !oSub:CanSetValue(cCampo)
                aaDD(aBloq,{cCampo,"o Protheus nao permite alterar este campo nesta verba"})
            ElseIf oSub:SetValue(cCampo,aEsper[nI][2])
                lMudou := .T.
            Else
                aRet := {cCampo,TextoMvc(oModel:GetErrorMessage())}
            EndIf
        EndIf
    Next nI
Next nVez
return aRet

//Confere se o modelo aberto e da verba e da filial certas.
Static Function ConfereMdl(aItem,cGrupo,lInclui,cErro)
Local oSub := oModel:GetModel("SRVMASTER")
Local lOk  := .T.

If lInclui
    lOk := oSub:SetValue("RV_COD",aItem[2])
EndIf
If !lOk
    cErro := "Nao foi possivel abrir a verba. "+TextoMvc(oModel:GetErrorMessage())
ElseIf !(AllTrim(oSub:GetValue("RV_COD")) == AllTrim(aItem[2]))
    lOk   := .F.
    cErro := "Por seguranca, nada foi alterado: a verba aberta nao era a esperada."
ElseIf !lInclui .And. !(AllTrim(oSub:GetValue("RV_FILIAL")) == cGrupo)
    lOk   := .F.
    cErro := "Por seguranca, nada foi alterado: a filial aberta nao era a esperada."
EndIf
return lOk

//Campos do eSocial e do calculo: se um deles for recusado, a verba nao e gravada, para nao enviar
//ao TAF uma verba incompleta.
Static Function CposCrit()
return {"RV_DESCDET","RV_NATUREZ","RV_INCIRF","RV_INCFGTS","RV_INCCP","RV_INCOP","RV_TETOP","RV_INCPIS","RV_CODFOL","RV_TIPOCOD"}

//Campo recusado: 1a vez marca para ir ao fim da ordem (pode depender de outro); 2a vez fica de fora
//e e informado no resumo. Campo critico nunca fica de fora: a verba nao e gravada.
//aEst = {campos a mover, campos de fora}. Retorna o texto do erro.
Static Function TrataRec(aRec,aEst)
Local cCampo := aRec[1]
Local cRet   := "Nao atualizada. O campo "+Titulo(cCampo)+" nao foi aceito: "+aRec[2]

If Ascan(aEst[1],{|x| x == cCampo}) == 0
    aaDD(aEst[1],cCampo)
    cRet := "Tentativa 1. "+cRet
ElseIf Ascan(CposCrit(),{|x| x == cCampo}) == 0
    aaDD(aEst[2],aRec)
EndIf
return cRet

//Passa os campos ja recusados para o fim da ordem de preenchimento.
Static Function ReordEsp(aEsper,aMovido)
Local aLinha := {}
Local cCampo := ""
Local nPos   := 0
Local nI     := 0

For nI := 1 to Len(aMovido)
    cCampo := aMovido[nI]
    nPos   := Ascan(aEsper,{|x| x[1] == cCampo})
    If nPos > 0
        aLinha := aEsper[nPos]
        ADel(aEsper,nPos)
        aEsper[Len(aEsper)] := aLinha
    EndIf
Next nI
return

//Campos que apontam para outra verba: se ela nao existe no destino, o GPEA040 recusaria. Deixa o
//campo de fora sem tentar e informa o motivo. Os passos seguintes verificam de novo.
//Tira da comparacao os campos que apontam para uma verba que nao existe nem na filial de origem
//(cadastro invalido na origem): nao ha o que copiar e nao deve virar pendencia.
Static Function RefInval(aEsper,nRecOri)
Local aNovo  := {}
Local cCampo := ""
Local cValid := ""
Local cOrig  := ""
Local xValor := Nil
Local nI     := 0

SRV->(DbGoTo(nRecOri))
cOrig := AllTrim(SRV->RV_FILIAL)
For nI := 1 to Len(aEsper)
    cCampo := aEsper[nI][1]
    xValor := aEsper[nI][2]
    cValid := StrTran(StrTran(Upper(AllTrim(GetSx3Cache(cCampo,"X3_VALID"))),"'",'"')," ","")
    If ValType(xValor) == "C" .And. !Empty(xValor) .And. 'EXISTCPO("SRV"' $ cValid .And. RecDest(cOrig,xValor) == 0
        FWLogMsg("INFO", , "GPE", "CIGPEP04", , , "Campo "+cCampo+" ignorado: verba "+AllTrim(xValor)+" nao existe na origem", , , )
    Else
        aaDD(aNovo,aEsper[nI])
    EndIf
Next nI
aSize(aEsper,0)
For nI := 1 to Len(aNovo)
    aaDD(aEsper,aNovo[nI])
Next nI
return

Static Function RefFalta(aEsper,cCod,cGrupo,aPula)
Local cCampo := ""
Local cValid := ""
Local xValor := Nil
Local nI     := 0

For nI := 1 to Len(aEsper)
    cCampo := aEsper[nI][1]
    xValor := aEsper[nI][2]
    If ValType(xValor) == "C" .And. !Empty(xValor)
        cValid := StrTran(Upper(AllTrim(GetSx3Cache(cCampo,"X3_VALID"))),"'",'"')
        If 'EXISTCPO("SRV"' $ StrTran(cValid," ","")
            If Ascan(aPula,{|x| x[1] == cCampo}) == 0 .And. RecDest(cGrupo,xValor) == 0
                aaDD(aPula,{cCampo,"informada a verba "+AllTrim(xValor)+", que nao existe nesta filial"})
            EndIf
        EndIf
    EndIf
Next nI
return

//Campos bloqueados entram nos motivos do resumo. Campo critico bloqueado cancela a verba.
//Campos que o GPEA040 preenche sozinho e bloqueia em varias verbas (HE Comissao, Impr. Verba).
//Sao copiados quando o Protheus permite; quando nao permite, a diferenca nao vira pendencia.
Static Function CposTol()
return {"RV_HECOMIS","RV_IMPRIPD"}

//Tira da lista de diferencas os campos de CposTol.
Static Function SemTol(aDif)
Local aRet := {}
Local nI   := 0

For nI := 1 to Len(aDif)
    If Ascan(CposTol(),{|x| x == aDif[nI]}) == 0
        aaDD(aRet,aDif[nI])
    EndIf
Next nI
return aRet

Static Function TrataBloq(aBloq,aPula,cErro)
Local aCrit  := CposCrit()
Local cCampo := ""
Local nI     := 0
Local lRet   := .T.

For nI := 1 to Len(aBloq)
    cCampo := aBloq[nI][1]
    If lRet .And. Ascan(aCrit,{|x| x == cCampo}) > 0
        lRet  := .F.
        cErro := "Nao atualizada. O campo "+Titulo(cCampo)+" esta diferente da origem e nao permite alteracao."
    EndIf
    If Ascan(CposTol(),{|x| x == cCampo}) == 0
        aaDD(aPula,aBloq[nI])
    EndIf
Next nI
return lRet

//Grava a verba no destino pelo modelo do GPEA040 (inclui ou altera). O registro a alterar e
//posicionado pelo Recno e conferido no modelo ANTES de gravar.
//lGrava volta .T. se a transacao pode ser confirmada.
//Retorna 1=gravou e conferiu, 2=erro, 3=ja estava igual, 4=gravou com campo pendente.
Static Function GravaSRV(aItem,aCampos,cGrupo,cErro,lGrava,aEst)
Local aEsper   := Esperado(aItem,aCampos,@cErro)
Local cCampo   := ""
Local aRecusa  := {}
Local aBloq    := {}
Local aRec     := {}
Local lMudou   := .F.
Local aDif     := {}
Local nRecDest := RecDest(cGrupo,aItem[2])
Local nRecPos  := aItem[1]
Local nI       := 0
Local nRet     := 2
Local oSub     := Nil
Local lInclui  := nRecDest == 0
Local lOk      := Empty(cErro)

If lOk
    RefInval(aEsper,aItem[1])
EndIf

If lOk .And. !lInclui
    nRecPos := nRecDest
    aDif    := SemTol(DifBanco(aEsper,nRecDest))
    If Len(aDif) == 0
        nRet := 3
        lOk  := .F.
    ElseIf SRV->RV_CODFOL $ "0006|0007" .And. !Empty(SRV->RV_CODFOL) .And. Ascan(aDif,{|x| x == "RV_IR"}) > 0
        //O GPEA040 pode abrir uma tela neste caso, o que travaria o processo.
        cErro := "Altere esta verba direto no cadastro de Verbas da filial (mudanca no campo "+Titulo("RV_IR")+")."
        lOk   := .F.
    EndIf
EndIf

If lOk
    aRecusa := aClone(aEst[2])
    RefFalta(aEsper,aItem[2],cGrupo,aRecusa)
    If !lInclui
        DissPend(nRecDest,aRecusa)
    EndIf
    ReordEsp(aEsper,aEst[1])
    //ATENCAO: carregar, definir a operacao e ativar o modelo TEM que ficar nesta funcao. Em funcao
    //separada, as variaveis M-> se perdem no retorno e a validacao dos campos derruba a execucao.
    Passo("abrir verba "+aItem[2])
    lMsErroAuto := .F.
    oModel := FwLoadModel("GPEA040")
    If lInclui
        oModel:SetOperation(MODEL_OPERATION_INSERT)
    Else
        oModel:SetOperation(MODEL_OPERATION_UPDATE)
    EndIf
    SRV->(DbGoTo(nRecPos))
    lOk := oModel:Activate()
    If lOk
        lOk := ConfereMdl(aItem,cGrupo,lInclui,@cErro)
    Else
        cErro := "Nao foi possivel abrir a verba. "+TextoMvc(oModel:GetErrorMessage())
    EndIf
    If lOk
        aRec := PreencheMdl(oModel:GetModel("SRVMASTER"),aEsper,aRecusa,@aBloq,@lMudou)
        If Len(aRec) > 0
            //Nao reabre a verba aqui: o proximo passo tenta de novo com outra ordem ou sem o campo.
            lOk   := .F.
            cErro := TrataRec(aRec,aEst)
        EndIf
    EndIf
EndIf

If lOk
    lOk := TrataBloq(aBloq,aRecusa,@cErro)
EndIf

If lOk .And. !lInclui .And. !lMudou
    lOk   := .F.
    nRet  := 4
    cErro := "Estes campos nao puderam ser copiados:"+MotivosRec(aRecusa,aDif)
EndIf

If lOk
    oSub := oModel:GetModel("SRVMASTER")
    //A verba de dissidio pode ainda nao existir no destino. Grava sem o dissidio e os
    //passos seguintes completam. Se nao completar, a verba fica com erro no resumo.
    If oSub:GetValue("RV_COMPL_") == "S" .And. Empty(oSub:GetValue("RV_CODCOM_"))
        oSub:SetValue("RV_COMPL_","N")
    EndIf
    Passo("validar verba "+aItem[2])
    SRV->(DbGoTo(nRecPos))
    lOk := oModel:VldData()
    If lOk
        Passo("gravar verba "+aItem[2])
        SRV->(DbGoTo(nRecPos))
        lOk := oModel:CommitData()
    EndIf
    If !lOk
        cErro := "O cadastro de Verbas nao aceitou a alteracao: "+TextoMvc(oModel:GetErrorMessage())
        If Len(aRecusa) > 0
            cErro += " Campos nao copiados:"+MotivosRec(aRecusa,{})
        EndIf
    EndIf
EndIf

If lOk
    Passo("conferir verba "+aItem[2])
    //Confere no banco. Se a verba do destino nao for encontrada, desfaz.
    SRV->(DbCommit())
    nRecDest := RecDest(cGrupo,aItem[2])
    If nRecDest == 0
        cErro := "Por seguranca, a alteracao foi desfeita: a verba nao foi encontrada depois de gravar."
    Else
        lGrava := .T.
        MarcaN(nRecDest)
        aDif := SemTol(DifBanco(aEsper,nRecDest))
        If Len(aDif) == 0
            nRet := 1
        Else
            nRet  := 4
            cErro := "Estes campos nao puderam ser copiados:"
            For nI := 1 to Len(aDif)
                cCampo := aDif[nI]
                If Ascan(CposCrit(),{|x| x == cCampo}) > 0
                    nRet := 2
                EndIf
                If Ascan(aRecusa,{|x| x[1] == cCampo}) == 0
                    aaDD(aRecusa,{cCampo,"ficou diferente da filial de origem"})
                EndIf
            Next nI
            cErro += MotivosRec(aRecusa,aDif)
        EndIf
    EndIf
EndIf
return nRet

//Se a verba de dissidio da origem nao existe no destino e o destino esta sem ela, o dissidio tambem
//fica pendente: ligar o dissidio sem a verba faria o cadastro recusar a alteracao inteira.
Static Function DissPend(nRecDest,aPula)
If Ascan(aPula,{|x| x[1] == "RV_CODCOM_"}) > 0 .And. Ascan(aPula,{|x| x[1] == "RV_COMPL_"}) == 0
    SRV->(DbGoTo(nRecDest))
    If Empty(SRV->RV_CODCOM_)
        aaDD(aPula,{"RV_COMPL_","depende da verba de dissidio, que nao existe nesta filial"})
    EndIf
EndIf
return

//Nome do campo para o usuario achar na tela de Verbas: "Titulo (aba Pasta, campo RV_XXX)".
Static Function Titulo(cCampo)
Local aAreaSXA := SXA->(GetArea())
Local cRet     := AllTrim(GetSx3Cache(cCampo,"X3_TITULO"))
Local cFolder  := GetSx3Cache(cCampo,"X3_FOLDER")
Local cAba     := ""

If Empty(cRet)
    cRet := cCampo
EndIf
If ValType(cFolder) == "C" .And. !Empty(cFolder)
    SXA->(DbSetOrder(1))
    If SXA->(DbSeek("SRV"+cFolder))
        cAba := AllTrim(XADescric())
    EndIf
EndIf
If Empty(cAba)
    cRet += " (campo "+cCampo+")"
Else
    cRet += " (aba "+cAba+", campo "+cCampo+")"
EndIf
SXA->(RestArea(aAreaSXA))
return cRet

//Texto com o motivo de cada campo recusado. aSo vazio = todos.
Static Function MotivosRec(aRecusa,aSo)
Local cRet   := ""
Local cCampo := ""
Local nI     := 0

For nI := 1 to Len(aRecusa)
    cCampo := aRecusa[nI][1]
    If Len(aSo) == 0 .Or. Ascan(aSo,{|x| x == cCampo}) > 0
        cRet += Chr(13)+Chr(10)+"  - "+Titulo(cCampo)+": "+aRecusa[nI][2]
    EndIf
Next nI
return cRet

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

//Mensagem de erro (e solucao) do modelo MVC.
Static Function TextoMvc(aErroMvc)
Local cRet := ""

If ValType(aErroMvc) == "A" .And. Len(aErroMvc) >= 6 .And. ValType(aErroMvc[6]) == "C"
    cRet := AllTrim(StrTran(StrTran(aErroMvc[6],Chr(13)," "),Chr(10)," "))
EndIf
return cRet

Static Function MenuDef()

Return FWMVCMenu("SRVMASTER")
