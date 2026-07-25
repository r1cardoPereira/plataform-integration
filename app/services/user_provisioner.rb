# app/services/user_provisioner.rb
#
# Serviço responsável por provisionar um novo usuário e vinculá-lo a um tenant (Customer).
# Requer que o customer_id pertença a um customer existente na plataforma.
# Apenas Master Admin pode invocar este fluxo (enforced no controller).
#
class UserProvisioner
  # Resultado encapsulado para evitar exceções como fluxo de controle.
  Result = Struct.new(:success?, :user, :errors, keyword_init: true)

  # Cria um novo usuário vinculado ao customer informado.
  #
  # Arguments:
  #   customer_id (String) - UUID do Customer (tenant) ao qual o usuário será vinculado.
  #   user_params (Hash)   - Atributos do usuário: name, email, password.
  #
  # Returns:
  #   UserProvisioner::Result com success?, user e errors.
  #
  # Raises:
  #   Nenhuma — falhas são capturadas e retornadas no Result.
  def self.call(customer_id:, user_params:)
    new(customer_id: customer_id, user_params: user_params).call
  end

  def initialize(customer_id:, user_params:)
    @customer_id = customer_id
    @user_params = user_params
  end

  def call
    customer = Customer.find_by(id: @customer_id)
    return failure([ "Tenant não encontrado com o ID informado." ]) unless customer

    user = User.new(
      email:                 @user_params[:email],
      password:              @user_params[:password],
      password_confirmation: @user_params[:password],
      customer:              customer,
      role:                  :regular
    )

    if user.save
      Result.new(success?: true, user: user, errors: [])
    else
      failure(user.errors.full_messages)
    end
  end

  private

  def failure(messages)
    Result.new(success?: false, user: nil, errors: messages)
  end
end
