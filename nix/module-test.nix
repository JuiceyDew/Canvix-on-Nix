self: {
  name = "canvix-nixos-module";

  nodes.machine = {
    imports = [ self.nixosModules.default ];
    services.canvix = {
      enable = true;
      environment.CANVIX_ADMIN_USERS = "admin";
    };
    virtualisation.memorySize = 2048;
    virtualisation.diskSize = 4096;
  };

  testScript = ''
    machine.wait_for_unit("canvix.service", timeout=900)
    machine.wait_until_succeeds("curl -sf http://127.0.0.1:3000/api/health", timeout=300)
    machine.succeed(
      "curl -sf 'http://127.0.0.1:3000/api/health?v=2' | grep -q '\"ok\":true'",
      "curl -sf -o /dev/null http://127.0.0.1:3000/",
      "test -s /var/lib/canvix/mcp-token",
    )
    token = machine.succeed("cat /var/lib/canvix/mcp-token").strip()
    machine.succeed(
      "curl -sf http://127.0.0.1:3000/api/mcp -H 'Authorization: Bearer " + token + "' "
      + "-H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' "
      + "-d '{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/list\",\"params\":{}}' | grep -q export_design"
    )
    # plugins enabled: the gate answers 503 only when CANVIX_PLUGINS is off
    machine.fail("curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:3000/api/plugins | grep -q 503")
    machine.systemctl("restart canvix.service")
    machine.wait_until_succeeds("curl -sf http://127.0.0.1:3000/api/health", timeout=300)
  '';
}
