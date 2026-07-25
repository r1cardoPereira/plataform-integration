# app/controllers/api/v1/jobs_controller.rb
class Api::V1::JobsController < Api::V1::AdminBaseController
  # GET /api/v1/jobs
  def index
    jobs = Job
      .joins(event: :project)
      .where(projects: { customer_id: current_customer.id })
      .order(created_at: :desc)
      .limit(200)

    jobs = jobs.where(status: params[:status]) if params[:status].present?

    render json: jobs.map { |j| serialize_job(j) }
  end

  # GET /api/v1/jobs/:id
  def show
    job = Job
      .joins(event: :project)
      .where(projects: { customer_id: current_customer.id })
      .find_by(id: params[:id])

    return render json: { error: "Job não encontrado." }, status: :not_found unless job

    render json: serialize_job(job)
  end

  private

  def serialize_job(job)
    {
      id:            job.id,
      status:        job.status,
      error_message: job.error_message,
      event_id:      job.event_id,
      created_at:    job.created_at,
      updated_at:    job.updated_at
    }
  end
end
