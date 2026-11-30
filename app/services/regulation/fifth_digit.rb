# Quinto dígito do número da autorização (módulo 26b; Valor 7, Q8): o tipo de
# APAC/AIH, escolhido pelo api. OCI → 7; APAC: créditos → 9, atributo 052
# (eletiva) → 6, senão 2; AIH: créditos → 8, atributo 051 → 5, senão 1.
module Regulation
  module FifthDigit
    module_function

    # attributes: os códigos de atributo do principal (texto). -> "1".."9".
    def for(kind:, financing:, attributes:)
      attributes = Array(attributes)
      case kind
      when "oci" then "7"
      when "apac" then pick(financing, attributes, credits: "9", attribute: "052", flagged: "6", default: "2")
      when "aih" then pick(financing, attributes, credits: "8", attribute: "051", flagged: "5", default: "1")
      else raise ArgumentError, "no authorization number for kind #{kind.inspect}"
      end
    end

    def pick(financing, attributes, credits:, attribute:, flagged:, default:)
      return credits if financing == "credits"

      attributes.include?(attribute) ? flagged : default
    end

    private_class_method :pick
  end
end
