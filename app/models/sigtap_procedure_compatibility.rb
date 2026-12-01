# app/models/sigtap_procedure_compatibility.rb
# Compatibilidade principal × secundário da SIGTAP (rl_procedimento_compativel,
# módulo 26b), com o instrumento de cada lado, o TP_COMPATIBILIDADE como vem
# (qual tipo conta como compatível é regra de quem lê, Q24) e a QT_PERMITIDA.
# Escrito só por Terminology::SigtapReader; imutável por trigger.
class SigtapProcedureCompatibility < PlatformRecord
  belongs_to :release, class_name: "TerminologyRelease"
end
