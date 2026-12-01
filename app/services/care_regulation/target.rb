# Alvo regulável (ADR 0044): especialidade (CBO 2002) ou procedimento SIGTAP.
# `group`: medical | dental | procedure. `name` é o nome mostrado em todo
# lugar (rota targets, pedido, fila, guia): na especialidade é o `label` do
# YAML ("Cardiologia", G12 #6); no procedimento, o nome da SIGTAP. Não leva
# dado de paciente. Módulo 26b (Q6): `authorization_kind` é o caminho pelo qual
# o alvo resolveu (bpa | apac | oci | aih; nulo quando montado fora do
# Targets.resolve/search).
module CareRegulation
  Target = Data.define(:type, :code, :name, :group, :label, :authorization_kind) do
    def initialize(type:, code:, name:, group:, label:, authorization_kind: nil) = super

    def to_json_hash = { code: code, name: name }
  end
end
