#import "@preview/charged-ieee:0.1.4": ieee

#set text(lang: "pt", region: "br")
#set document(title: [Controlador de Três Elevadores em VHDL])
#show "Abstract": "Resumo"
#show regex("Index [Tt]erms"): "Palavras-chave"
#show "References": "Referências"
#show "TABLE": "TABELA"

#show: ieee.with(
  title: [Controlador de Três Elevadores em VHDL],
  abstract: [
    Este trabalho apresenta um controlador para três elevadores em um prédio de 33 andares. O projeto combina controladores locais, divididos em Parte Operativa e Parte de Controle, e um escalonador de chamadas externas. Um testbench VHDL verifica 12 cenários de inicialização, movimento, atendimento, concorrência e limites. Na rodada integrada com a Parte Operativa implementada, seis cenários passaram. Os demais identificaram falhas na baixa de chamadas após a abertura da porta e no registro de uma chamada de descida no térreo.
  ],
  authors: (
    (
      name: "Acírio Gabriel Ferreira Barbosa",
      department: [Instituto Metrópole Digital],
      organization: [UFRN],
      location: [Natal, RN, Brasil],
      email: "gabriel.barbosa.137@ufrn.edu.br",
    ),
    (
      name: "Luiz Renan da Silva Pontes",
      department: [Instituto Metrópole Digital],
      organization: [UFRN],
      location: [Natal, RN, Brasil],
      email: "luizrenanpontes@gmail.com",
    ),
    (
      name: "Ramon Cândido Jales de Barros",
      department: [Instituto Metrópole Digital],
      organization: [UFRN],
      location: [Natal, RN, Brasil],
      email: "ramon.jales.700@ufrn.edu.br",
    ),
    (
      name: "Pedro Lúcio de Azevedo",
      department: [Instituto Metrópole Digital],
      organization: [UFRN],
      location: [Natal, RN, Brasil],
      email: "pedro.azevedo.706@ufrn.edu.br",
    ),
  ),
  index-terms: ("VHDL", "Circuitos Lógicos", "Elevadores", "Escalonamento", "Verificação funcional"),
  bibliography: bibliography("refs.bib"),
  figure-supplement: [Fig.],
)

= Introdução

O sistema controla três elevadores independentes em um edifício de 33 andares, numerados de 0 a 32. Cada cabine recebe pedidos internos de destino. As chamadas externas informam o andar e o sentido desejado. O projeto distribui essas chamadas entre as três cabines e acompanha seu atendimento. Os requisitos funcionais e os 12 cenários obrigatórios seguem o enunciado da disciplina @enunciado.

= Parte Operativa

_Seção a completar pelo integrante 1._
// Incluir o diagrama de blocos da PO, as tabelas de comandos e estados da PO
// e as respostas sobre a expansão para 100 andares e 10 elevadores.

= Parte de Controle e controlador local

_Seção a completar pelo integrante 2._
// Incluir a FSM, a política de movimento e um exemplo de interação PO/PC
// durante um atendimento local, com a forma de onda correspondente.

= Escalonador global

_Seção a completar pelo integrante 3._
// Descrever o caminho de uma chamada externa, a separação PO/PC do
// escalonador, a seleção da cabine, o desempate e o tratamento da espera.
// Incluir a interação PO/PC durante um atendimento de chamada global.

#include "integracao-verificacao.typ"

// Após a rodada final, atualizar também o resumo e conferir o total de 10 a 12 páginas.
