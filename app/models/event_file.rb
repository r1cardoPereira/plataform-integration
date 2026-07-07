class EventFile < ApplicationRecord
  belongs_to :event

  validates :storage_key, presence: true
  validates :file_name, presence: true
end
