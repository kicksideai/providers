-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local client = require("client")

type DiscoveryRequest = {q: string?, parent_id: string?, cursor: string?}
type ResourceMetadata = {id: integer?, account: client.Account?}
type Resource = {
    id: string, name: string, type: string, parent_id: string?, url: string?,
    selectable: boolean, drillable: boolean, metadata: ResourceMetadata?,
}
type DiscoveryResult = {success: boolean, resources: {Resource}?, next_cursor: string?, error: string?}
type TestResult = {success: boolean, account: client.Account, details: {account: client.Account}}
type BoundRequest = {connection_id: string?, deadline: string?, review_id: string?, idempotency_key: string?, version: string?}

type RemoteRecord = {[string]: unknown}
type MutationDelivery = {origin: string, identity_key: string, stable: boolean?}
type Mutation = {
    operation: string, path: string, method: string, check_fields: string, fields: string,
    body: unknown?, query: client.Query?, delivery: MutationDelivery?,
    version: (RemoteRecord) -> string?,
    authorize: ((RemoteRecord) -> error?)?,
}
type MutationResult = {success: boolean, data: RemoteRecord?, error: string?, error_kind: string?, replayed: boolean?}
type Project = (RemoteRecord) -> RemoteRecord?
type Send = () -> (client.Result?, string?, error?)

type ContentMutation = {connection_id: string?, deadline: string?, review_id: string?, idempotency_key: string?, version: string?,
    id: integer?, post_type: string?, action: string?, status: string?, date_gmt: string?, payload: table?, revision_id: integer?}
type TermMutation = {connection_id: string?, deadline: string?, review_id: string?, idempotency_key: string?, version: string?,
    id: integer?, post_type: string?, taxonomy: string?, terms: {integer}?, name: string?, slug: string?, description: string?, parent: integer?}
type MediaMutation = {connection_id: string?, deadline: string?, review_id: string?, idempotency_key: string?, version: string?,
    id: integer?, alt_text: string?, caption: string?, title: string?}
type CommentMutation = {connection_id: string?, deadline: string?, review_id: string?, idempotency_key: string?, version: string?,
    id: integer?, action: string?}
type SiteMutation = {connection_id: string?, deadline: string?, review_id: string?, idempotency_key: string?, version: string?,
    id: integer?, collection: string?, action: string?, payload: table?, settings: table?}
type UserMutation = {connection_id: string?, deadline: string?, review_id: string?, idempotency_key: string?, version: string?,
    id: integer?, name: string?, description: string?, role: string?, first_name: string?, last_name: string?}

return {
    DiscoveryRequest = DiscoveryRequest,
    Resource = Resource,
    DiscoveryResult = DiscoveryResult,
    TestResult = TestResult,
    ContentMutation = ContentMutation,
    TermMutation = TermMutation,
    MediaMutation = MediaMutation,
    CommentMutation = CommentMutation,
    SiteMutation = SiteMutation,
    UserMutation = UserMutation,
    BoundRequest = BoundRequest,
    Mutation = Mutation,
    MutationDelivery = MutationDelivery,
    MutationResult = MutationResult,
    Project = Project,
    Send = Send,
    RemoteRecord = RemoteRecord,
}
