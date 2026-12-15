# spec/requests/api/v1/events_admin_spec.rb
require "rails_helper"

RSpec.describe "API Admin de Eventos & Retry", type: :request do
  let(:customer) { Customer.create!(name: "Events Corp", slug: "events-corp") }
  let(:user)     { User.create!(email: "events@corp.com", password: "password123", customer: customer, role: :admin_customer) }
  let(:project)  { Project.create!(name: "Projeto Eventos", customer: customer) }
  let(:jwt)      { Warden::JWTAuth::UserEncoder.new.call(user, :user, nil).first }
  let(:headers)  { { "Authorization" => "Bearer #{jwt}" } }

  describe "GET /api/v1/events" do
    it "filtra por status e event_type com paginação e isolamento de tenant" do
      Event.create!(project: project, external_id: "e1", event_type: "order.paid", payload: { a: 1 }, status: "SUCCESS")
      Event.create!(project: project, external_id: "e2", event_type: "order.paid", payload: { a: 2 }, status: "FAILED")
      Event.create!(project: project, external_id: "e3", event_type: "user.signup", payload: { a: 3 }, status: "FAILED")

      outro = Customer.create!(name: "Alheio", slug: "alheio-events")
      outro_proj = Project.create!(name: "Proj Alheio", customer: outro)
      Event.create!(project: outro_proj, external_id: "e4", event_type: "order.paid", payload: { a: 4 }, status: "FAILED")

      get "/api/v1/events", params: { status: "FAILED", event_type: "order.paid", page: 1, per_page: 10 }, headers: headers

      expect(response).to have_http_status(:ok)
      body = JSON.parse(response.body)
      expect(body["data"].size).to eq(1)
      expect(body["data"].first["external_id"]).to eq("e2")
      expect(body["meta"]["total"]).to eq(1)
    end

    it "filtra por project_id no banco evitando paginação quebrada entre projetos e tenants" do
      other_project = Project.create!(name: "Projeto Secundário", customer: customer)
      Event.create!(project: project, external_id: "p1_ev", event_type: "order.paid", payload: { a: 1 }, status: "SUCCESS")
      Event.create!(project: other_project, external_id: "p2_ev", event_type: "order.paid", payload: { a: 2 }, status: "SUCCESS")

      outro = Customer.create!(name: "Tenant Externo", slug: "tenant-ext-ev")
      alien_project = Project.create!(name: "Alien", customer: outro)
      Event.create!(project: alien_project, external_id: "p3_ev", event_type: "order.paid", payload: { a: 3 }, status: "SUCCESS")

      get "/api/v1/events", params: { project_id: other_project.id }, headers: headers
      expect(response).to have_http_status(:ok)
      body = JSON.parse(response.body)
      expect(body["data"].map { |e| e["external_id"] }).to eq([ "p2_ev" ])
      expect(body["meta"]["total"]).to eq(1)

      get "/api/v1/events", params: { project_id: alien_project.id }, headers: headers
      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)["data"]).to be_empty
    end

    it "rejeita token ausente, inválido ou revogado na JwtDenylist" do
      get "/api/v1/events"
      expect(response).to have_http_status(:unauthorized)

      get "/api/v1/events", headers: { "Authorization" => "Bearer invalid.jwt.token" }
      expect(response).to have_http_status(:unauthorized)

      payload = Warden::JWTAuth::TokenDecoder.new.call(jwt)
      JwtDenylist.create!(jti: payload["jti"], exp: Time.zone.at(payload["exp"]))
      get "/api/v1/events", headers: headers
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "GET /api/v1/events/:id e POST /api/v1/events/:id/retry" do
    let!(:failed_event) do
      ev = Event.create!(project: project, external_id: "e_fail", event_type: "order.paid", payload: { x: 1 }, status: "FAILED")
      ev.jobs.create!(status: "failed", error_message: "Timeout")
      ev
    end

    it "retorna detalhes com payload/jobs e reprocessa evento FAILED" do
      get "/api/v1/events/#{failed_event.id}", headers: headers
      expect(response).to have_http_status(:ok)
      detail = JSON.parse(response.body)
      expect(detail["payload"]).to eq("x" => 1)
      expect(detail["jobs"].size).to eq(1)

      expect {
        post "/api/v1/events/#{failed_event.id}/retry", headers: headers
      }.to have_enqueued_job(ProcessEventJob).with(failed_event.id)

      expect(response).to have_http_status(:ok)
      expect(failed_event.reload.status).to eq("PENDING")
    end

    it "bloqueia retry em evento não FAILED e retorna 404 para outro tenant" do
      ok_event = Event.create!(project: project, external_id: "e_ok", event_type: "order.paid", payload: { x: 2 }, status: "SUCCESS")
      post "/api/v1/events/#{ok_event.id}/retry", headers: headers
      expect(response).to have_http_status(:unprocessable_entity)

      outro = Customer.create!(name: "Outro Ev", slug: "outro-ev")
      outro_proj = Project.create!(name: "Outro P", customer: outro)
      alien_ev = Event.create!(project: outro_proj, external_id: "e_alien", event_type: "order.paid", payload: { x: 3 }, status: "FAILED")

      get "/api/v1/events/#{alien_ev.id}", headers: headers
      expect(response).to have_http_status(:not_found)

      post "/api/v1/events/#{alien_ev.id}/retry", headers: headers
      expect(response).to have_http_status(:not_found)
    end
  end
end
