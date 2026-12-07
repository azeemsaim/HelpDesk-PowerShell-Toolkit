# VPN connected but internal resources fail

Evidence: `Test-SupportConnectivity` is tested against real IPv4 and IPv6 loopback listeners and passed on hosted Windows, Ubuntu and macOS. VPN client and gateway steps are a **reference procedure**. A worked example with routing tables and DNS is in the separate networking lab candidate.

## 1. Reported problem

"VPN says connected, but I can't open the file share or the intranet."

## 2. Information to collect

The VPN client and profile, the exact resource (hostname, not "the drive"), whether *any* internal resource works, and the user's home network range (some home routers use the same private range as the office).

## 3. Isolate the cause

Use the layers in order. Each step either passes or tells you where to look:

1. **Tunnel.** Does the VPN adapter have an address and does the client log show a completed connection?
2. **Routing.** Is there a route for the internal range through the tunnel? Split tunnelling may route only some subnets.
3. **Name resolution.** Does the internal name resolve **to the internal address** using the VPN's DNS server?
4. **Transport.** Does TCP reach the service port (445 for SMB, 443 for an intranet)?
5. **Application and authentication.** If TCP connects, the network is fine and the problem is permissions, the service or credentials.

## 4. Commands

```powershell
Get-NetIPConfiguration                      # VPN adapter address and DNS servers
Get-NetRoute -AddressFamily IPv4 | Sort-Object DestinationPrefix
Resolve-DnsName fileserver.example.test
Import-Module ./HelpDeskToolkit.psd1
Test-SupportConnectivity -Target fileserver.example.test -Port 445 -IncludeAddresses
```

## 5. Interpret

| Result | Meaning |
| --- | --- |
| `DNS: Failed` but the IP works | The VPN DNS server isn't being used. Check the DNS suffix and adapter DNS order. |
| Name resolves to a public or unexpected address | Split DNS isn't applied. The query is going to the home router. |
| `TCP: TimedOut` and no route for the subnet | Routing, split tunnel or home network range overlaps the office range. |
| `TCP: ConnectionRefused` | The path works and the service isn't listening on that port. Escalate to the service owner. |
| `TCP: Connected` but access denied | The network is not the problem. Check permissions or authentication. |

## 6. Safe remediation

Reconnect the VPN, flush the DNS cache (`ipconfig /flushdns`), or connect from a different network to test the overlap theory. Don't ask the user to change their home router settings without guidance.

## 7. When to escalate

Missing routes or DNS settings pushed by the VPN profile, overlapping address ranges needing a network design change, or gateway capacity issues across many users.

## 8. Document

Record which layer failed, the evidence (route, DNS answer, TCP result), and the fix. Don't share the user's home IP beyond the ticket.
