-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
type Settings = {access_key_id: string?, secret_access_key: string?, configuration_set: string?}
type Config = {access_key_id: string, secret_access_key: string, configuration_set: string?, url: string, region: string}
type Attachment = {RawContent: string, FileName: string, ContentType: string?, ContentDisposition: string,
    ContentId: string?, ContentTransferEncoding: string}
type ErrorResponse = {message: string?, Message: string?, __type: string?}
type SendResponse = {MessageId: string?}

return {Settings = Settings, Config = Config, Attachment = Attachment, ErrorResponse = ErrorResponse, SendResponse = SendResponse}
