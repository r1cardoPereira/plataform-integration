class Customer < ApplicationRecord
  has_many :users, dependent: :destroy
  has_many :projects, dependent: :destroy
  has_many :agent_tokens, dependent: :destroy

  validates :name, presence: true
  validates :slug, presence: true, uniqueness: true
end
