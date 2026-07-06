# app/lib/custom_failure_app.rb

class CustomFailureApp < Devise::FailureApp
  # Sobrescreve o método de resposta padrão do Devise
  def respond
    if request.format == :json || request.headers["Accept"]&.include?("application/json")
      json_error_response
    else
      # Fallback seguro caso mude algo no futuro
      super
    end
  end

  private

  # Retorna um formato limpo de erro HTTP 401 para o React consumir facilmente
  def json_error_response
    self.status = 401
    self.content_type = "application/json"
    self.response_body = {
      error: "Não autorizado",
      message: i18n_message # Captura a mensagem traduzida do Devise (ex: senha inválida)
    }.to_json
  end
end
