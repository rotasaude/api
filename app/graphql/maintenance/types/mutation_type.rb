module Maintenance
  module Types
    class MutationType < BaseObject
      description "Escritas da API de manutenção"

      field :invite_maintainer, mutation: Mutations::InviteMaintainer
      field :deactivate_maintainer, mutation: Mutations::DeactivateMaintainer
      field :create_maintenance_token, mutation: Mutations::CreateMaintenanceToken
      field :revoke_maintenance_token, mutation: Mutations::RevokeMaintenanceToken
      field :save_protocol_draft, mutation: Mutations::SaveProtocolDraft
      field :submit_protocol_for_review, mutation: Mutations::SubmitProtocolForReview
      field :publish_protocol, mutation: Mutations::PublishProtocol
      field :activate_protocol, mutation: Mutations::ActivateProtocol
      field :retire_protocol, mutation: Mutations::RetireProtocol
      field :revert_protocol_activation, mutation: Mutations::RevertProtocolActivation
      field :set_city_feature, mutation: Mutations::SetCityFeature
      field :import_medication_catalog, mutation: Mutations::ImportMedicationCatalog
      field :import_anvisa_lists, mutation: Mutations::ImportAnvisaLists
      # Q12: a API de manutenção inteira só é desenhada em development, test e
      # staging (config/routes.rb); em produção a carga OBM é a rake.
      field :import_obm_catalog, mutation: Mutations::ImportObmCatalog
      field :import_supply_catalog, mutation: Mutations::ImportSupplyCatalog
      field :set_bnafar_environment, mutation: Mutations::SetBnafarEnvironment
      field :set_city_pec_origin, mutation: Mutations::SetCityPecOrigin
      field :rotate_city_pec_hmac_key, mutation: Mutations::RotateCityPecHmacKey
      field :upsert_lab_exam_template, mutation: Mutations::UpsertLabExamTemplate
      field :upsert_lab_analyte_template, mutation: Mutations::UpsertLabAnalyteTemplate
      field :upsert_care_line_template, mutation: Mutations::UpsertCareLineTemplate
      field :publish_notifiable_disease_list, mutation: Mutations::PublishNotifiableDiseaseList
      field :build_field_map, mutation: Mutations::BuildFieldMap
      field :refresh_field_map_base, mutation: Mutations::RefreshFieldMapBase
    end
  end
end
