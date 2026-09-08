# app/services/onboarding_service.rb
#
# Serviço responsável por concluir o onboarding pós-OAuth.
# Cria o Customer com slug derivado do nome da organização,
# vincula o usuário ao Customer e o promove a admin_customer.
#
class OnboardingService
  Result = Struct.new(:success?, :customer, :errors, keyword_init: true)

  # Executa o onboarding para o usuário autenticado.
  #
  # @param user [User] usuário autenticado via OAuth, ainda sem customer
  # @param organization_name [String] nome da organização informado no onboarding
  # @return [Result] resultado com success?, customer e errors
  def self.call(user:, organization_name:)
    new(user: user, organization_name: organization_name).call
  end

  def initialize(user:, organization_name:)
    @user              = user
    @organization_name = organization_name.to_s.strip
  end

  # @return [Result]
  def call
    return already_done_error if @user.onboarding_complete?
    return blank_name_error   if @organization_name.blank?

    slug = generate_slug(@organization_name)

    ActiveRecord::Base.transaction do
      customer = Customer.create!(name: @organization_name, slug: slug)
      @user.update!(customer: customer, role: :admin_customer)
      Result.new(success?: true, customer: customer, errors: [])
    end
  rescue ActiveRecord::RecordInvalid => e
    Result.new(success?: false, customer: nil, errors: e.record.errors.full_messages)
  rescue ActiveRecord::RecordNotUnique
    Result.new(success?: false, customer: nil, errors: [ "Já existe uma organização com esse nome. Tente outro." ])
  end

  private

  # Gera um slug URL-safe a partir do nome da organização.
  # Exemplo: "Açaí & Tecnologia Ltda!" → "acai-tecnologia-ltda"
  #
  # @param name [String]
  # @return [String]
  def generate_slug(name)
    base = name.parameterize
    base = "organizacao" if base.blank?

    slug   = base
    suffix = 2
    while Customer.exists?(slug: slug)
      slug = "#{base}-#{suffix}"
      suffix += 1
    end
    slug
  end

  def already_done_error
    Result.new(success?: false, customer: nil, errors: [ "Onboarding já foi concluído para este usuário." ])
  end

  def blank_name_error
    Result.new(success?: false, customer: nil, errors: [ "O nome da organização não pode ficar em branco." ])
  end
end
