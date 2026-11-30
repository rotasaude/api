# app/models/sigtap_procedure_habilitation.rb
# Habilitação exigida do estabelecimento para o procedimento da SIGTAP
# (rl_procedimento_habilitacao, módulo 26b); grupo de habilitação nulo quando
# o arquivo o traz em branco. Escrito só por Terminology::SigtapReader;
# imutável por trigger.
class SigtapProcedureHabilitation < PlatformRecord
  belongs_to :release, class_name: "TerminologyRelease"
end
