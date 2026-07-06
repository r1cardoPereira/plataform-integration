class Job < ApplicationRecord
  belongs_to :event

  validates :status, presence: true
end
