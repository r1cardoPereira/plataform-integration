# app/controllers/api/v1/auth/sessions_controller.rb
class Api::V1::Auth::SessionsController < Devise::SessionsController
  respond_to :json

  def set_flash_message!(*args); end
  def set_flash_message(*args); end

  private

  # Invocado automaticamente após o login bem-sucedido
  def respond_with(resource, _opts = {})
    render json: {
      message: "Login efetuado com sucesso.",
      user: {
        id: resource.id,
        email: resource.email,
        customer_id: resource.customer_id
      }
    }, status: :ok
  end

  # CORREÇÃO: Adicionado *args para aceitar o parâmetro dinâmico do Devise-JWT
  def respond_to_on_destroy(*args)
    render json: {
      message: "Logout efetuado com sucesso. Token inserido na denylist."
    }, status: :ok
  end
end
