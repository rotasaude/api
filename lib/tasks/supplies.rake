# lib/tasks/supplies.rake
# Catálogo de materiais da plataforma (módulo 27). Em produção o caminho é esta
# rake; fora dela, também importSupplyCatalog no maintenance.
namespace :supplies do
  desc "Importa o CATMAT classes 6515 e 6550 (materiais) e as unidades de fornecimento da API aberta do Compras.gov"
  task import_catmat: :environment do
    result = Supplies::CatalogImport.call(by: "rake")
    abort("[supplies] catálogo: #{result.reason} #{result.message}") if result.failure?
    puts "[supplies] catálogo ativo: +#{result.payload[:added]} ~#{result.payload[:changed]} -#{result.payload[:removed]}"
  end
end
