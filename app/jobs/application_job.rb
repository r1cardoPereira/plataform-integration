# app/jobs/application_job.rb
class ApplicationJob < ActiveJob::Base
  # Linha padrão para lidar com deadlocks de banco de dados de forma automática
  # retry_on ActiveRecord::Deadlocked

  # Descarta o job se o registro do banco de dados já tiver sido excluído antes da execução
  # discard_on ActiveJob::DeserializationError
end
