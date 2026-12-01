function operator(proxies) {
  if (!Array.isArray(proxies)) return [];
  const vpsMap = new Map();
  const cityCounters = new Map();

  // ===== 0. 手动映射：你的 Azure 9 台如果名字/域名里没信息，在这里填 IP -> 城市 =====
  // 格式 "IP或域名": "城市"，例如 "20.1.2.3": "大阪", "xxx.westus2.cloudapp.azure.com": "西雅图"
  // 从你截图的 Azure 面板里复制 IP 填进去，填了这里就优先用这里，不走下面猜
  const CUSTOM_MAP = {
    // "20.0.0.1": "大阪",
    // "20.0.0.2": "瑞典",
  };

  const PROVIDERS = [
    ["oracle", "Oracle"], ["甲骨文", "Oracle"],
    ["azure", "Azure"], ["微软", "Azure"],
    ["aws", "AWS"], ["amazon", "AWS"],
    ["gcp", "GCP"], ["google", "GCP"],
    ["digitalocean", "DO"], ["vultr", "Vultr"],
    ["linode", "Linode"], ["akamai", "Linode"],
    ["hetzner", "Hetzner"], ["ovh", "OVH"],
    ["bandwagon", "搬瓦工"], ["bwh", "搬瓦工"],
    ["dmit", "DMIT"], ["racknerd", "RackNerd"],
    ["cloudcone", "CloudCone"], ["kurun", "Kurun"],
    ["aliyun", "阿里云"], ["alibaba", "阿里云"],
    ["tencent", "腾讯云"],
    ["cloudflare", "CF"], ["workers", "CF"], ["pages", "CF"],
  ];

  // Azure 区域代码放最前面，长词优先
  const LOCATIONS = [
    ["ap-tokyo-1", "东京"], ["ap-osaka-1", "大阪"],
    ["ap-chuncheon-1", "春川"], ["ap-seoul-1", "首尔"],
    ["ap-singapore-1", "新加坡"],
    ["ap-kulai-1", "古来"], ["ap-kulai-2", "古来"],
    ["us-sanjose-1", "圣何塞"], ["us-phoenix-1", "凤凰城"],
    ["us-ashburn-1", "阿什本"],
    ["eu-frankfurt-1", "法兰克福"], ["eu-amsterdam-1", "阿姆斯特丹"],
    ["uk-london-1", "伦敦"], ["ap-sydney-1", "悉尼"],
    ["ap-mumbai-1", "孟买"],
    // --- Azure 官方区域名 ---
    ["eastasia", "香港"], ["southeastasia", "新加坡"],
    ["japaneast", "东京"], ["japanwest", "大阪"],
    ["koreacentral", "首尔"], ["koreasouth", "釜山"],
    ["westus2", "西雅图"], ["westus3", "凤凰城"], ["westus", "美西"],
    ["eastus2", "美东"], ["eastus", "美东"],
    ["centralus", "芝加哥"], ["northcentralus", "芝加哥"], ["southcentralus", "德州"],
    ["swedencentral", "瑞典"], ["switzerlandnorth", "苏黎世"],
    ["germanywestcentral", "法兰克福"], ["francecentral", "巴黎"],
    ["uksouth", "伦敦"], ["ukwest", "英国"],
    ["northeurope", "爱尔兰"], ["westeurope", "荷兰"],
    ["centralindia", "印度"], ["southindia", "班加罗尔"], ["westindia", "孟买"],
    ["indonesiacentral", "印度尼西亚"],
    ["australiaeast", "悉尼"], ["australiasoutheast", "墨尔本"],
    ["canadacentral", "多伦多"], ["canadaeast", "蒙特利尔"],
    ["brazilsouth", "圣保罗"], ["uaenorth", "迪拜"],
    // --- 城市英文/中文 ---
    ["tokyo", "东京"], ["东京", "东京"],
    ["osaka", "大阪"], ["大阪", "大阪"],
    ["chuncheon", "春川"], ["春川", "春川"],
    ["seoul", "首尔"], ["首尔", "首尔"],
    ["singapore", "新加坡"], ["新加坡", "新加坡"],
    ["kulai", "古来"], ["古来", "古来"],
    ["kualalumpur", "吉隆坡"], ["吉隆坡", "吉隆坡"],
    ["sanjose", "圣何塞"], ["圣何塞", "圣何塞"],
    ["phoenix", "凤凰城"], ["凤凰城", "凤凰城"],
    ["ashburn", "阿什本"], ["阿什本", "阿什本"],
    ["frankfurt", "法兰克福"], ["法兰克福", "法兰克福"],
    ["amsterdam", "阿姆斯特丹"], ["阿姆斯特丹", "阿姆斯特丹"],
    ["london", "伦敦"], ["伦敦", "伦敦"],
    ["paris", "巴黎"], ["巴黎", "巴黎"],
    ["sydney", "悉尼"], ["悉尼", "悉尼"],
    ["melbourne", "墨尔本"], ["墨尔本", "墨尔本"],
    ["mumbai", "孟买"], ["孟买", "孟买"],
    ["hongkong", "香港"], ["香港", "香港"],
    ["taipei", "台北"], ["台北", "台北"],
    ["manila", "马尼拉"], ["bangkok", "曼谷"],
    ["seattle", "西雅图"], ["西雅图", "西雅图"],
    ["losangeles", "洛杉矶"], ["洛杉矶", "洛杉矶"],
    ["chicago", "芝加哥"], ["芝加哥", "芝加哥"],
    ["newyork", "纽约"], ["纽约", "纽约"],
    ["toronto", "多伦多"], ["montreal", "蒙特利尔"],
    ["stockholm", "斯德哥尔摩"], ["sweden", "瑞典"], ["瑞典", "瑞典"],
    ["zurich", "苏黎世"],
    // 印度尼西亚必须在印度前面
    ["indonesia", "印度尼西亚"], ["印度尼西亚", "印度尼西亚"],
    ["jakarta", "雅加达"], ["雅加达", "雅加达"],
    ["oregon", "俄勒冈"], ["俄勒冈", "俄勒冈"],
    ["saopaulo", "圣保罗"], ["dubai", "迪拜"],
    ["japan", "日本"], ["日本", "日本"],
    ["korea", "韩国"], ["韩国", "韩国"],
    ["taiwan", "台湾"], ["台湾", "台湾"],
    ["malaysia", "马来西亚"], ["马来西亚", "马来西亚"],
    ["india", "印度"], ["印度", "印度"],
    ["germany", "德国"], ["德国", "德国"],
    ["france", "法国"], ["法国", "法国"],
    ["netherlands", "荷兰"], ["荷兰", "荷兰"],
    ["unitedkingdom", "英国"], ["英国", "英国"],
    ["unitedstates", "美国"], ["美国", "美国"],
    ["australia", "澳大利亚"], ["澳大利亚", "澳大利亚"],
    ["canada", "加拿大"], ["加拿大", "加拿大"],
    ["jp", "日本"], ["kr", "韩国"], ["sg", "新加坡"],
    ["hk", "香港"], ["tw", "台湾"], ["my", "马来西亚"],
    ["us", "美国"], ["de", "德国"], ["fr", "法国"],
    ["nl", "荷兰"], ["uk", "英国"], ["gb", "英国"],
    ["au", "澳大利亚"], ["ca", "加拿大"], ["in", "印度"],
  ];

  const PROTO_MAP = [
    ["hysteria2", "hy2"], ["hysteria", "hy"],
    ["tuic", "tuic"], ["anytls", "atls"],
    ["trojan", "tr"], ["vmess", "vm"],
    ["vless", "vl"], ["shadowsocks", "ss"], ["snell", "snell"],
  ];

  const getHost = (s) => {
    if (!s) return "";
    let v = String(s).toLowerCase().trim();
    if (v.startsWith("[")) {
      const e = v.indexOf("]");
      if (e !== -1) return v.slice(1, e);
    }
    const c = (v.match(/:/g) || []).length;
    if (c === 1) return v.split(":")[0];
    return v;
  };

  const norm = (s) => String(s || "").toLowerCase().replace(/[^a-z0-9\u4e00-\u9fa5]/g, "");

  const getProvider = (lowerName, serverRaw) => {
    for (const [k, n] of PROVIDERS) if (lowerName.includes(k)) return n;
    if (serverRaw.includes("azure") || serverRaw.includes("cloudapp")) return "Azure";
    if (serverRaw.includes("amazonaws") || serverRaw.includes("compute.amazonaws")) return "AWS";
    if (serverRaw.includes("googleusercontent") || serverRaw.includes("googlecloud")) return "GCP";
    if (serverRaw.includes("oraclecloud") || serverRaw.includes("oci")) return "Oracle";
    if (lowerName.includes("oregon") || lowerName.includes("俄勒冈")) return "GCP";
    return "Other";
  };

  const matchLocation = (lowerName) => {
    const n = norm(lowerName);
    for (const [key, display] of LOCATIONS) {
      const nk = norm(key);
      if (nk.length <= 2) {
        const re = new RegExp(`(^|[^a-z])${nk}([^a-z]|$)`);
        if (re.test(lowerName) || re.test(n)) return display;
      } else if (lowerName.includes(key) || n.includes(nk)) {
        return display;
      }
    }
    return "未知";
  };

  const getProto = (p, lowerName) => {
    const t = (p.type || "").toLowerCase();
    for (const [k, s] of PROTO_MAP) if (t.includes(k)) return s;
    for (const [k, s] of PROTO_MAP) if (lowerName.includes(k)) return s;
    if (lowerName.includes("vm")) return "vm";
    if (lowerName.includes("vl")) return "vl";
    if (lowerName.includes("ss")) return "ss";
    return "proxy";
  };

  const getNumber = (host, groupKey) => {
    if (!host) return 1;
    if (!vpsMap.has(host)) {
      const next = (cityCounters.get(groupKey) || 0) + 1;
      cityCounters.set(groupKey, next);
      vpsMap.set(host, next);
    }
    return vpsMap.get(host);
  };

  return proxies.map((p) => {
    if (!p) return p;
    p.flag = false;
    const serverRaw = p.server ? String(p.server).toLowerCase() : "";
    const host = getHost(p.server);
    const cleanName = p.name ? String(p.name).replace(/[\uD800-\uDBFF][\uDC00-\uDFFF]|\u2705|\u270A|\u2122|\uFE0F/g, "").trim() : "";
    const lowerName = cleanName.toLowerCase();

    // GCP 俄勒冈
    if (
      lowerName.includes("us-free") || lowerName.includes("usfree") ||
      lowerName.includes("oregon") || lowerName.includes("俄勒冈") ||
      serverRaw.includes("gcp.123690.app") ||
      serverRaw.startsWith("35.212.") || serverRaw.startsWith("34.3.")
    ) {
      const num = getNumber(host, "GCP-俄勒冈");
      const proto = getProto(p, lowerName);
      const v6Tag = serverRaw.includes(":") ? "-v6" : "";
      p.name = `GCP-俄勒冈-${proto}${v6Tag}-${num}`;
      return p;
    }

    // 0. 手动映射优先
    let location = CUSTOM_MAP[host] || CUSTOM_MAP[serverRaw] || "未知";
    let provider = getProvider(lowerName, serverRaw);

    if (location === "未知") {
      location = matchLocation(lowerName);
      if (location === "未知" && serverRaw) location = matchLocation(serverRaw);
    }
    // 兜底：名字里有汉字城市就直接拿来用，不再变未知
    // 比如 "大阪—278701"、"瑞典——lxycgi"、"印度尼西亚—softs" 都能兜住
    if (location === "未知" && cleanName) {
      const m = cleanName.match(/[\u4e00-\u9fa5]{2,6}/);
      if (m) location = m[0];
    }

    const proto = getProto(p, lowerName);
    const v6Tag = serverRaw.includes(":") ? "-v6" : "";
    const groupKey = `${provider}-${location}`;
    const num = getNumber(host || `${provider}-${location}-${proto}-${lowerName}`, groupKey);
    p.name = `${provider}-${location}-${proto}${v6Tag}-${num}`;
    return p;
  });
}
