require 'rails_helper'

RSpec.describe User, type: :model do
  let!(:customer) { Customer.create!(name: "Test Customer", slug: "test-customer") }

  describe ".from_omniauth" do
    let(:auth) do
      OmniAuth::AuthHash.new(
        provider: 'google_oauth2',
        uid: '123456789',
        info: {
          email: 'social@example.com',
          image: 'https://example.com/avatar.png'
        }
      )
    end

    context "quando o usuário não existe" do
      it "cria um novo usuário com os dados do provedor social" do
        expect {
          user = User.from_omniauth(auth)
          expect(user.email).to eq('social@example.com')
          expect(user.provider).to eq('google_oauth2')
          expect(user.uid).to eq('123456789')
        }.to change(User, :count).by(1)
      end
    end

    context "quando o usuário já existe por e-mail" do
      let!(:existing_user) do
        User.create!(
          email: 'social@example.com',
          password: 'password123',
          customer: customer
        )
      end

      it "atualiza o provider e uid do usuário existente" do
        user = User.from_omniauth(auth)
        expect(user.id).to eq(existing_user.id)
        expect(user.provider).to eq('google_oauth2')
        expect(user.uid).to eq('123456789')
      end
    end
  end
end
