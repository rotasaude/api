# app/models/sigtap_financing.rb
# Tipo de financiamento da SIGTAP (tb_financiamento: 04 FAEC, 06 MAC...; módulo
# 26b). Escrito só por Terminology::SigtapReader; imutável por trigger.
class SigtapFinancing < PlatformRecord
  belongs_to :release, class_name: "TerminologyRelease"
end
