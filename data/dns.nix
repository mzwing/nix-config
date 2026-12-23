{
  port = 53;

  servers = {
    mzwing-azure = {
      address = "100.91.123.90";
      role = "overseas";
    };
    mzwing-lycheen-us = {
      address = "100.83.106.100";
      role = "overseas";
    };
    mzwing-huaweicloud-gz = {
      address = "100.127.98.96";
      role = "domestic";
    };
    mzwing-matrix = {
      address = "100.116.24.23";
      # Userspace tsnet without system_interface delivers incoming tailnet traffic via tun0
      extraListenAddresses = ["198.51.100.1"];
      role = "campus";
    };
  };

  campusDomains = [
    "sysu.edu.cn"
    "matrix.moe"
    "sysumsc.cn"
    "sysumsc.com"
  ];

  campusUpstreams = [
    "192.168.134.1"
    "202.116.64.2"
    "202.116.64.3"
  ];

  domesticExtraDomains = [
    "ai.service.mzwing.eu.org"
    "edgeone.nix-cache.service.mzwing.eu.org"
    "hf-mirror.com"
    "hybgzs.com"
    "knot.service.mzwing.eu.org"
  ];

  domesticUpstreams = [
    {
      addr = "https://dns.alidns.com/dns-query";
      dial_addr = "223.5.5.5";
    }
    {
      addr = "https://dns.alidns.com/dns-query";
      dial_addr = "223.6.6.6";
    }
    {
      addr = "https://doh.pub/dns-query";
      dial_addr = "1.12.12.12";
    }
    {
      addr = "https://doh.pub/dns-query";
      dial_addr = "120.53.53.53";
    }
  ];

  overseasUpstreams = [
    {
      addr = "https://cloudflare-dns.com/dns-query";
      dial_addr = "1.1.1.1";
    }
    {
      addr = "https://cloudflare-dns.com/dns-query";
      dial_addr = "1.0.0.1";
    }
    {
      addr = "https://dns.google/dns-query";
      dial_addr = "8.8.8.8";
    }
    {
      addr = "https://dns.google/dns-query";
      dial_addr = "8.8.4.4";
    }
    {
      addr = "https://unfiltered.adguard-dns.com/dns-query";
      dial_addr = "94.140.14.140";
    }
    {
      addr = "https://unfiltered.adguard-dns.com/dns-query";
      dial_addr = "94.140.14.141";
    }
  ];
}
