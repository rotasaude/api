# app/models/sigtap_procedure.rb
class SigtapProcedure < PlatformRecord
  belongs_to :release, class_name: "TerminologyRelease"

  # Módulo 26b (Valor 8): valor do procedimento na competência — SA + SH + SP,
  # em centavos; nulo (release antiga ou valor zerado no arquivo) conta como 0.
  def amount_total_cents
    amount_sa_cents.to_i + amount_sh_cents.to_i + amount_sp_cents.to_i
  end
end
