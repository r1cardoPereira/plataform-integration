# app/controllers/api/v1/customers_controller.rb
class Api::V1::CustomersController < Api::V1::AdminBaseController
  before_action :require_master_admin!

  # GET /api/v1/customers
  def index
    customers = Customer.includes(:projects, :users).order(created_at: :desc)

    render json: customers.map { |c|
      {
        id:             c.id,
        name:           c.name,
        slug:           c.slug,
        status:         c.respond_to?(:status) ? c.status : "active",
        projects_count: c.projects.size,
        users_count:    c.users.size,
        created_at:     c.created_at
      }
    }
  end

  # POST /api/v1/customers
  def create
    customer = Customer.new(customer_params)
    customer.slug = customer_params[:name].to_s.parameterize if customer.slug.blank?

    if customer.save
      render json: { id: customer.id, name: customer.name, slug: customer.slug },
             status: :created
    else
      render json: { error: "Falha na validação", messages: customer.errors.full_messages },
             status: :unprocessable_entity
    end
  end

  private

  def customer_params
    params.require(:customer).permit(:name, :slug)
  end
end
