-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local client = require("client")

type DiscoveryRequest = {q: string?, parent_id: string?, cursor: string?, deadline: string?}
type ResourceMetadata = {id: integer?, account: client.Account?}
type Resource = {
    id: string, name: string, type: string, parent_id: string?, url: string?,
    selectable: boolean, drillable: boolean, metadata: ResourceMetadata?,
}
type DiscoveryResult = {success: boolean, resources: {Resource}?, next_cursor: string?, error: string?}
type TestResult = {success: boolean, account: client.Account, details: {account: client.Account, woocommerce_verified: boolean?}}
type ReadRequest = {connection_id: string?, deadline: string?, action: string?, id: integer?, page: integer?,
    limit: integer?, search: string?, edit_context: boolean?, post_type: string?, taxonomy: string?,
    post_id: integer?, status: string?, slug: string?}
type BoundRequest = {connection_id: string?, deadline: string?, version: string?}
type RemoteRecord = {[string]: unknown}
type Mutation = {
    path: string, method: string, check_fields: string?, fields: string,
    body: unknown?, query: client.Query?,
    version: (RemoteRecord) -> string?,
    before_send: ((RemoteRecord) -> error?)?,
}
type MutationResult = {success: boolean, data: RemoteRecord}
type Project = (RemoteRecord) -> RemoteRecord?

type ContentInput = {title: string?, content: string?, format: string?, status: string?, date_gmt: string?,
    post_type: string?, excerpt: string?, slug: string?, template: string?, featured_media: integer?,
    parent: integer?, author: integer?, refreshes_post_id: integer?, sticky: boolean?}
type ContentMutation = {connection_id: string?, deadline: string?, version: string?,
    id: integer?, post_type: string?, action: string?, status: string?, date_gmt: string?, payload: ContentInput?, revision_id: integer?}
type TermMutation = {connection_id: string?, deadline: string?, version: string?,
    id: integer?, post_type: string?, taxonomy: string?, terms: {integer}?, name: string?, slug: string?, description: string?, parent: integer?}
type MediaMutation = {connection_id: string?, deadline: string?, version: string?,
    id: integer?, alt_text: string?, caption: string?, title: string?, upload_id: string?, url: string?, filename: string?}
type CommentMutation = {connection_id: string?, deadline: string?, version: string?,
    id: integer?, action: string?, post_id: integer?, comment_id: integer?, content: string?}
type SiteMutation = {connection_id: string?, deadline: string?, version: string?,
    id: integer?, collection: string?, action: string?, payload: RemoteRecord?, settings: RemoteRecord?, plugin: string?}
type UserMutation = {connection_id: string?, deadline: string?, version: string?, username: string?, email: string?,
    id: integer?, reassign_user_id: integer?, name: string?, description: string?, role: string?, first_name: string?, last_name: string?}
type SinkRequest<T> = {sink_op: string?, origin: string?, automation_ref: {id: string}?,
    config: {connection_id: string?}?, input: T?, deadline: string?,
    dest_ref: RemoteRecord?, dest_version: string?}

return {
    DiscoveryRequest = DiscoveryRequest,
    Resource = Resource,
    DiscoveryResult = DiscoveryResult,
    TestResult = TestResult,
    ReadRequest = ReadRequest,
    ContentInput = ContentInput,
    ContentMutation = ContentMutation,
    TermMutation = TermMutation,
    MediaMutation = MediaMutation,
    CommentMutation = CommentMutation,
    SiteMutation = SiteMutation,
    UserMutation = UserMutation,
    BoundRequest = BoundRequest,
    Mutation = Mutation,
    MutationResult = MutationResult,
    Project = Project,
    RemoteRecord = RemoteRecord,
    SinkRequest = SinkRequest,
}
