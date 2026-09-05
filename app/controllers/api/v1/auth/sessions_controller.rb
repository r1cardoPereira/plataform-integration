# app/controllers/api/v1/auth/sessions_controller.rb
class Api::V1::Auth::SessionsController < Devise::SessionsController
  respond_to :json

  def set_flash_message!(*args); end
  def set_flash_message(*args); end

  private

  # Invocado automaticamente após o login bem-sucedido pelo Devise-JWT.
  # O token JWT fica exclusivamente no header Authorization (decisão 1B).
  # O body expõe id, email e role para o frontend montar o auth store.
  def respond_with(resource, _opts = {})
    token = request.env['warden-jwt_auth.token'] || response.headers['Authorization']&.sub(/^Bearer\s+/, '')
    render json: {
      message: "Login efetuado com sucesso.",
      token: token,
      user: {
        id:    resource.id,
        email: resource.email,
        role:  resource.role
      }
    }, status: :ok
  end

  # Aceita parâmetro dinâmico do Devise-JWT no destroy
  def respond_to_on_destroy(*args)
    render json: {
      message: "Logout efetuado com sucesso. Token inserido na denylist."
    }, status: :ok
  end
end
