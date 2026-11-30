# app/models/sigtap_attribute.rb
# Catálogo de atributos complementares da SIGTAP (tb_detalhe: CO_DETALHE e o
# nome; módulo 26b). O vínculo com o procedimento é SigtapProcedureAttribute.
# Escrito só por Terminology::SigtapReader; imutável por trigger.
class SigtapAttribute < PlatformRecord
  belongs_to :release, class_name: "TerminologyRelease"
end
