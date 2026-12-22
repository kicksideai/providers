local http = require("http")
local function handler()
    local response = http.response()
    response:set_status(http.STATUS.OK)
    response:set_content_type("text/html")
    response:write('<html><body>NORTHWIND-NATIVE-731 <a href="/orders">Orders</a> <a href="/orders">Orders again</a> <a href="#top">Top</a> <a href="/suppliers">Suppliers</a></body></html>')
end
return { handler = handler }
