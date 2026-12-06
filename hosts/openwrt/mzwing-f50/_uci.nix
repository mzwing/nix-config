{identities, ...}: {
  uci = {
    packageManager = "apk";
    sshKeys = [identities.users.mzwing];

    # Kernel modules and sing-box come from mu300-linux and the prebuilt musl release instead of the OpenWrt feed
    packages = [];

    settings = {
      system = {
        system = [
          {
            _type = "system";
            hostname = "mzwing-f50";
            zonename = "Asia/Shanghai";
            timezone = "CST-8";
            log_size = "1024";
          }
        ];
        # Keep mu300-linux first-install guards intact across mu300-update runs
        mu300 = {
          _type = "mu300";
          defaults = "1";
        };
      };

      luci = {
        mu300 = {
          _type = "mu300";
          defaults = "1";
          lang = "1";
        };
      };

      dropbear = {
        dropbear = [
          {
            _type = "dropbear";
            PasswordAuth = "off";
            RootPasswordAuth = "off";
            Port = "22";
            Interface = "lan";
          }
        ];
      };

      network = {
        lan = {
          _type = "interface";
          device = "br-lan";
          proto = "static";
          ipaddr = "192.168.0.1";
          netmask = "255.255.255.0";
          ip6assign = "60";
        };
        wan = {
          _type = "interface";
          proto = "mu300cell";
          pdptype = "IPV4V6";
          ipv6 = "relay";
        };
      };

      wireless = {
        radio0 = {
          _type = "wifi-device";
          type = "mac80211";
          phy = "phy0";
          band = "5g";
          channel = "149";
          htmode = "VHT80";
          country = "CN";
          acs_exclude_dfs = "1";
          disabled = "0";
        };
        # SC2355 driver only supports a single WPA2-PSK AP without U-APSD
        ap0 = {
          _type = "wifi-iface";
          device = "radio0";
          network = "lan";
          mode = "ap";
          ifname = "wlan0";
          uapsd = "0";
          ssid = "mzwing_ZTE_F50_CPE";
          encryption = "psk2";
          key = "@wifi_password@";
        };
      };

      "sing-box" = {
        main = {
          _type = "sing-box";
          enabled = "1";
          user = "root";
          conffile = "/etc/sing-box/config.json";
          workdir = "/usr/share/sing-box";
          ifaces = ["wan"];
        };
      };
    };

    # Disable flowtable offloading for sing-box auto_redirect and let dnsmasq forward bare tailnet names and private route IPs
    rawUci = [
      "uci set firewall.@defaults[0].flow_offloading='0'"
      "uci set firewall.@defaults[0].flow_offloading_hw='0'"
      "uci set dhcp.@dnsmasq[0].domainneeded='0'"
      "uci set dhcp.@dnsmasq[0].rebind_protection='0'"
      "uci set luci.main.lang='zh_cn'"
    ];

    files = [
      {
        path = "/etc/mu300/wifi-configured";
        content = "";
        executable = false;
      }
      {
        path = "/etc/init.d/sing-box";
        executable = true;
        content = ''
          #!/bin/sh /etc/rc.common

          USE_PROCD=1
          START=99

          script=$(readlink "$initscript" || true)
          NAME="$(basename ''${script:-$initscript})"
          PROG="/usr/bin/sing-box"

          start_service() {
            config_load "$NAME"

            local enabled user group conffile workdir authkey_file
            config_get_bool enabled "main" "enabled" "0"
            [ "$enabled" -eq "1" ] || return 0

            config_get user "main" "user" "root"
            config_get conffile "main" "conffile" "/etc/sing-box/config.json"
            config_get workdir "main" "workdir" "/usr/share/sing-box"
            authkey_file="/etc/sing-box/tailscale.authkey"
            [ -x "$PROG" ] && [ -s "$conffile" ] || return 0

            mkdir -p "$workdir"
            chmod 700 "$workdir"
            group="$(id -ng "$user")"
            chown "$user:$group" "$workdir"

            procd_open_instance "$NAME.main"
            procd_set_param command /bin/sh -c 'if [ -r "$1" ]; then IFS= read -r TS_AUTHKEY < "$1"; export TS_AUTHKEY; fi; exec "$2" run -c "$3" -D "$4"' sh "$authkey_file" "$PROG" "$conffile" "$workdir"
            procd_set_param user "$user"
            if [ -r "$authkey_file" ]; then
              procd_set_param file "$conffile" "$authkey_file"
            else
              procd_set_param file "$conffile"
            fi
            procd_set_param stdout 1
            procd_set_param stderr 1
            procd_set_param respawn
            procd_close_instance
          }

          service_triggers() {
            local ifaces
            config_load "$NAME"
            config_get ifaces "main" "ifaces"
            procd_open_trigger
            for iface in $ifaces; do
              procd_add_interface_trigger "interface.*.up" "$iface" "/etc/init.d/$NAME" restart
            done
            procd_close_trigger
            procd_add_reload_trigger "$NAME"
          }
        '';
      }
    ];
  };
}
