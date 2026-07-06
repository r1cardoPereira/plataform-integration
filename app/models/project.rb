class Project < ApplicationRecord
  belongs_to :customer
  has_many :integrations, dependent: :destroy
  has_many :events, dependent: :destroy
  has_secure_token :api_key, length: 36

  validates :name, presence: true
end
