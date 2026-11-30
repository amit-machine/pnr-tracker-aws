resource "aws_dynamodb_table" "tracking" {
  name         = var.table_name
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "trackingId"

  attribute {
    name = "trackingId"
    type = "S"
  }

  # pnr-track-request uses this to reject a duplicate active PNR/email pair.
  attribute {
    name = "trackingKey"
    type = "S"
  }

  global_secondary_index {
    name            = "PnrEmailIndex"
    projection_type = "ALL"

    key_schema {
      attribute_name = "trackingKey"
      key_type       = "HASH"
    }
  }

  point_in_time_recovery {
    enabled = var.enable_dynamodb_pitr
  }

  server_side_encryption {
    enabled = true
  }

  deletion_protection_enabled = true

  lifecycle {
    prevent_destroy = true
  }
}
