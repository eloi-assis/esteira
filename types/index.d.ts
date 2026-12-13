// Contrato do estado do plugin: o que a faixa acima da caixa de mensagem le ao desenhar.

// Tom de cada parte da faixa: neutro (apagado), bom, alerta ou ruim.
export type Tom = 'neutro' | 'bom' | 'alerta' | 'ruim'
export type Parte = { texto: string; tom: Tom }

declare module 'claude-code' {
  interface PluginState {
    // null: fora de projeto com esteira, nada a mostrar.
    esteira: { faixa: Parte[] | null }
  }
}
