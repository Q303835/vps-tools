function operator(proxies) {
  // 甲骨文版：与 rename-all 相同逻辑，额外保留 ARM/AMD 架构标识
  if (!Array.isArray(proxies)) return [];
  const vpsMap = new Map();
  const cityCounters = new Map();

  // ===== 0. 手动映射：名字/域名里没地区信息的机器，在这里填 IP -> 城市 =====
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
    ["hosthatch", "HostHatch"], ["buyvm", "BuyVM"], ["greencloud", "GreenCloud"],
    ["misaka", "Misaka"], ["cloudflare", "CF"], ["workers", "CF"], ["pages", "CF"],
  ];

  // Azure 区域代码放最前面，长词优先
  const LOCATIONS = [
    ["ap-tokyo-1", "东京"], ["ap-osaka-1", "大阪"], ["ap-chuncheon-1", "春川"], ["ap-seoul-1", "首尔"],
    ["ap-singapore-1", "新加坡"], ["ap-kulai-1", "古来"], ["ap-kulai-2", "古来"], ["ap-batam-1", "巴淡"],
    ["ap-sydney-1", "悉尼"], ["ap-melbourne-1", "墨尔本"], ["ap-mumbai-1", "孟买"], ["ap-hyderabad-1", "海得拉巴"],
    ["us-sanjose-1", "圣何塞"], ["us-phoenix-1", "凤凰城"], ["us-ashburn-1", "阿什本"], ["us-chicago-1", "芝加哥"],
    ["eu-frankfurt-1", "法兰克福"], ["eu-amsterdam-1", "阿姆斯特丹"], ["eu-paris-1", "巴黎"], ["eu-marseille-1", "马赛"],
    ["eu-milan-1", "米兰"], ["eu-madrid-1", "马德里"], ["eu-stockholm-1", "斯德哥尔摩"], ["eu-zurich-1", "苏黎世"],
    ["uk-london-1", "伦敦"], ["ca-toronto-1", "多伦多"], ["ca-montreal-1", "蒙特利尔"], ["sa-saopaulo-1", "圣保罗"],
    ["sa-santiago-1", "圣地亚哥"], ["sa-bogota-1", "波哥大"], ["mx-queretaro-1", "克雷塔罗"], ["me-dubai-1", "迪拜"],
    ["me-jeddah-1", "吉达"], ["me-abudhabi-1", "阿布扎比"], ["me-riyadh-1", "利雅得"], ["il-jerusalem-1", "耶路撒冷"],
    ["af-johannesburg-1", "约翰内斯堡"], ["southeastasia", "新加坡"], ["eastasia", "香港"], ["japaneast", "东京"],
    ["japanwest", "大阪"], ["koreacentral", "首尔"], ["koreasouth", "釜山"], ["indonesiacentral", "雅加达"],
    ["malaysiawest", "吉隆坡"], ["centralindia", "浦那"], ["southindia", "金奈"], ["westindia", "孟买"],
    ["westus2", "西雅图"], ["westus3", "凤凰城"], ["westus", "美西"], ["eastus2", "美东"],
    ["eastus", "美东"], ["northcentralus", "芝加哥"], ["southcentralus", "德州"], ["centralus", "芝加哥"],
    ["swedencentral", "瑞典"], ["switzerlandnorth", "苏黎世"], ["switzerlandwest", "日内瓦"], ["germanywestcentral", "法兰克福"],
    ["francecentral", "巴黎"], ["francesouth", "马赛"], ["uksouth", "伦敦"], ["ukwest", "英国"],
    ["northeurope", "爱尔兰"], ["westeurope", "荷兰"], ["polandcentral", "华沙"], ["italynorth", "米兰"],
    ["spaincentral", "马德里"], ["norwayeast", "奥斯陆"], ["qatarcentral", "多哈"], ["israelcentral", "特拉维夫"],
    ["uaenorth", "迪拜"], ["uaecentral", "阿布扎比"], ["australiasoutheast", "墨尔本"], ["australiaeast", "悉尼"],
    ["australiacentral", "堪培拉"], ["newzealandnorth", "奥克兰"], ["canadacentral", "多伦多"], ["canadaeast", "蒙特利尔"],
    ["brazilsouth", "圣保罗"], ["chilecentral", "圣地亚哥"], ["mexicocentral", "墨西哥"], ["southafricanorth", "约翰内斯堡"],
    ["ap-northeast-1", "东京"], ["ap-northeast-2", "首尔"], ["ap-northeast-3", "大阪"], ["ap-southeast-1", "新加坡"],
    ["ap-southeast-2", "悉尼"], ["ap-southeast-3", "雅加达"], ["ap-southeast-4", "墨尔本"], ["ap-southeast-5", "吉隆坡"],
    ["ap-east-1", "香港"], ["ap-south-1", "孟买"], ["ap-south-2", "海得拉巴"], ["eu-west-1", "爱尔兰"],
    ["eu-west-2", "伦敦"], ["eu-west-3", "巴黎"], ["eu-central-1", "法兰克福"], ["eu-central-2", "苏黎世"],
    ["eu-north-1", "斯德哥尔摩"], ["eu-south-1", "米兰"], ["eu-south-2", "马德里"], ["us-east-1", "弗吉尼亚"],
    ["us-east-2", "俄亥俄"], ["us-west-1", "加利福尼亚"], ["us-west-2", "俄勒冈"], ["ca-central-1", "加拿大"],
    ["sa-east-1", "圣保罗"], ["me-central-1", "阿布扎比"], ["me-south-1", "巴林"], ["af-south-1", "开普敦"],
    ["il-central-1", "特拉维夫"], ["asia-northeast1", "东京"], ["asia-northeast2", "大阪"], ["asia-northeast3", "首尔"],
    ["asia-east1", "台湾"], ["asia-east2", "香港"], ["asia-southeast1", "新加坡"], ["asia-southeast2", "雅加达"],
    ["asia-south1", "孟买"], ["asia-south2", "德里"], ["australia-southeast1", "悉尼"], ["australia-southeast2", "墨尔本"],
    ["europe-west1", "比利时"], ["europe-west2", "伦敦"], ["europe-west3", "法兰克福"], ["europe-west4", "荷兰"],
    ["europe-west6", "苏黎世"], ["europe-west8", "米兰"], ["europe-west9", "巴黎"], ["europe-west10", "柏林"],
    ["europe-west12", "都灵"], ["europe-north1", "芬兰"], ["europe-central2", "华沙"], ["europe-southwest1", "马德里"],
    ["us-west1", "俄勒冈"], ["us-west2", "洛杉矶"], ["us-central1", "艾奥瓦"], ["us-east1", "南卡罗来纳"],
    ["us-east4", "弗吉尼亚"], ["us-south1", "德州"], ["northamerica-northeast1", "蒙特利尔"], ["northamerica-northeast2", "多伦多"],
    ["southamerica-east1", "圣保罗"], ["southamerica-west1", "圣地亚哥"], ["me-central1", "多哈"], ["me-central2", "沙特"],
    ["me-west1", "特拉维夫"], ["africa-south1", "约翰内斯堡"], ["tokyo", "东京"], ["东京", "东京"],
    ["osaka", "大阪"], ["大阪", "大阪"], ["chuncheon", "春川"], ["春川", "春川"],
    ["seoul", "首尔"], ["首尔", "首尔"], ["busan", "釜山"], ["釜山", "釜山"],
    ["singapore", "新加坡"], ["新加坡", "新加坡"], ["kualalumpur", "吉隆坡"], ["吉隆坡", "吉隆坡"],
    ["kulai", "古来"], ["古来", "古来"], ["batam", "巴淡"], ["巴淡", "巴淡"],
    ["jakarta", "雅加达"], ["雅加达", "雅加达"], ["hongkong", "香港"], ["香港", "香港"],
    ["taipei", "台北"], ["台北", "台北"], ["manila", "马尼拉"], ["马尼拉", "马尼拉"],
    ["bangkok", "曼谷"], ["曼谷", "曼谷"], ["hanoi", "河内"], ["河内", "河内"],
    ["hochiminh", "胡志明"], ["胡志明", "胡志明"], ["mumbai", "孟买"], ["孟买", "孟买"],
    ["pune", "浦那"], ["浦那", "浦那"], ["hyderabad", "海得拉巴"], ["海得拉巴", "海得拉巴"],
    ["chennai", "金奈"], ["金奈", "金奈"], ["bangalore", "班加罗尔"], ["班加罗尔", "班加罗尔"],
    ["delhi", "德里"], ["德里", "德里"], ["dhaka", "达卡"], ["达卡", "达卡"],
    ["karachi", "卡拉奇"], ["卡拉奇", "卡拉奇"], ["wuhan", "武汉"], ["武汉", "武汉"],
    ["sanjose", "圣何塞"], ["圣何塞", "圣何塞"], ["phoenix", "凤凰城"], ["凤凰城", "凤凰城"],
    ["ashburn", "阿什本"], ["阿什本", "阿什本"], ["virginia", "弗吉尼亚"], ["弗吉尼亚", "弗吉尼亚"],
    ["seattle", "西雅图"], ["西雅图", "西雅图"], ["oregon", "俄勒冈"], ["俄勒冈", "俄勒冈"],
    ["losangeles", "洛杉矶"], ["洛杉矶", "洛杉矶"], ["california", "加利福尼亚"], ["加利福尼亚", "加利福尼亚"],
    ["chicago", "芝加哥"], ["芝加哥", "芝加哥"], ["newyork", "纽约"], ["纽约", "纽约"],
    ["miami", "迈阿密"], ["迈阿密", "迈阿密"], ["dallas", "达拉斯"], ["达拉斯", "达拉斯"],
    ["denver", "丹佛"], ["丹佛", "丹佛"], ["atlanta", "亚特兰大"], ["亚特兰大", "亚特兰大"],
    ["boston", "波士顿"], ["波士顿", "波士顿"], ["texas", "德州"], ["德州", "德州"],
    ["toronto", "多伦多"], ["多伦多", "多伦多"], ["montreal", "蒙特利尔"], ["蒙特利尔", "蒙特利尔"],
    ["vancouver", "温哥华"], ["温哥华", "温哥华"], ["saopaulo", "圣保罗"], ["圣保罗", "圣保罗"],
    ["santiago", "圣地亚哥"], ["圣地亚哥", "圣地亚哥"], ["bogota", "波哥大"], ["波哥大", "波哥大"],
    ["lima", "利马"], ["利马", "利马"], ["buenosaires", "布宜诺斯艾利斯"], ["布宜诺斯艾利斯", "布宜诺斯艾利斯"],
    ["mexicocity", "墨西哥城"], ["墨西哥城", "墨西哥城"], ["london", "伦敦"], ["伦敦", "伦敦"],
    ["frankfurt", "法兰克福"], ["法兰克福", "法兰克福"], ["berlin", "柏林"], ["柏林", "柏林"],
    ["amsterdam", "阿姆斯特丹"], ["阿姆斯特丹", "阿姆斯特丹"], ["paris", "巴黎"], ["巴黎", "巴黎"],
    ["marseille", "马赛"], ["马赛", "马赛"], ["milan", "米兰"], ["米兰", "米兰"],
    ["madrid", "马德里"], ["马德里", "马德里"], ["warsaw", "华沙"], ["华沙", "华沙"],
    ["stockholm", "斯德哥尔摩"], ["斯德哥尔摩", "斯德哥尔摩"], ["zurich", "苏黎世"], ["苏黎世", "苏黎世"],
    ["geneva", "日内瓦"], ["日内瓦", "日内瓦"], ["oslo", "奥斯陆"], ["奥斯陆", "奥斯陆"],
    ["helsinki", "赫尔辛基"], ["赫尔辛基", "赫尔辛基"], ["brussels", "布鲁塞尔"], ["布鲁塞尔", "布鲁塞尔"],
    ["vienna", "维也纳"], ["维也纳", "维也纳"], ["prague", "布拉格"], ["布拉格", "布拉格"],
    ["budapest", "布达佩斯"], ["布达佩斯", "布达佩斯"], ["dublin", "都柏林"], ["都柏林", "都柏林"],
    ["lisbon", "里斯本"], ["里斯本", "里斯本"], ["athens", "雅典"], ["雅典", "雅典"],
    ["istanbul", "伊斯坦布尔"], ["伊斯坦布尔", "伊斯坦布尔"], ["sydney", "悉尼"], ["悉尼", "悉尼"],
    ["melbourne", "墨尔本"], ["墨尔本", "墨尔本"], ["perth", "珀斯"], ["珀斯", "珀斯"],
    ["brisbane", "布里斯班"], ["布里斯班", "布里斯班"], ["auckland", "奥克兰"], ["奥克兰", "奥克兰"],
    ["dubai", "迪拜"], ["迪拜", "迪拜"], ["abudhabi", "阿布扎比"], ["阿布扎比", "阿布扎比"],
    ["doha", "多哈"], ["多哈", "多哈"], ["riyadh", "利雅得"], ["利雅得", "利雅得"],
    ["jeddah", "吉达"], ["吉达", "吉达"], ["jerusalem", "耶路撒冷"], ["耶路撒冷", "耶路撒冷"],
    ["telaviv", "特拉维夫"], ["特拉维夫", "特拉维夫"], ["johannesburg", "约翰内斯堡"], ["约翰内斯堡", "约翰内斯堡"],
    ["capetown", "开普敦"], ["开普敦", "开普敦"], ["cairo", "开罗"], ["开罗", "开罗"],
    ["nairobi", "内罗毕"], ["内罗毕", "内罗毕"], ["indonesia", "印度尼西亚"], ["印度尼西亚", "印度尼西亚"],
    ["japan", "日本"], ["日本", "日本"], ["korea", "韩国"], ["韩国", "韩国"],
    ["taiwan", "台湾"], ["台湾", "台湾"], ["malaysia", "马来西亚"], ["马来西亚", "马来西亚"],
    ["india", "印度"], ["印度", "印度"], ["thailand", "泰国"], ["泰国", "泰国"],
    ["vietnam", "越南"], ["越南", "越南"], ["philippines", "菲律宾"], ["菲律宾", "菲律宾"],
    ["germany", "德国"], ["德国", "德国"], ["france", "法国"], ["法国", "法国"],
    ["netherlands", "荷兰"], ["荷兰", "荷兰"], ["sweden", "瑞典"], ["瑞典", "瑞典"],
    ["poland", "波兰"], ["波兰", "波兰"], ["italy", "意大利"], ["意大利", "意大利"],
    ["spain", "西班牙"], ["西班牙", "西班牙"], ["switzerland", "瑞士"], ["瑞士", "瑞士"],
    ["unitedkingdom", "英国"], ["英国", "英国"], ["ireland", "爱尔兰"], ["爱尔兰", "爱尔兰"],
    ["unitedstates", "美国"], ["美国", "美国"], ["canada", "加拿大"], ["加拿大", "加拿大"],
    ["mexico", "墨西哥"], ["墨西哥", "墨西哥"], ["brazil", "巴西"], ["巴西", "巴西"],
    ["australia", "澳大利亚"], ["澳大利亚", "澳大利亚"], ["newzealand", "新西兰"], ["新西兰", "新西兰"],
    ["china", "中国"], ["中国", "中国"], ["tyo", "东京"], ["nrt", "东京"],
    ["hnd", "东京"], ["kix", "大阪"], ["icn", "首尔"], ["sin", "新加坡"],
    ["hkg", "香港"], ["tpe", "台北"], ["kul", "吉隆坡"], ["cgk", "雅加达"],
    ["bth", "巴淡"], ["syd", "悉尼"], ["mel", "墨尔本"], ["per", "珀斯"],
    ["bne", "布里斯班"], ["akl", "奥克兰"], ["fra", "法兰克福"], ["ber", "柏林"],
    ["ams", "阿姆斯特丹"], ["lon", "伦敦"], ["lhr", "伦敦"], ["cdg", "巴黎"],
    ["zrh", "苏黎世"], ["arn", "斯德哥尔摩"], ["waw", "华沙"], ["mxp", "米兰"],
    ["mad", "马德里"], ["dxb", "迪拜"], ["doh", "多哈"], ["jnb", "约翰内斯堡"],
    ["cpt", "开普敦"], ["gru", "圣保罗"], ["scl", "圣地亚哥"], ["bog", "波哥大"],
    ["yyz", "多伦多"], ["yvr", "温哥华"], ["ord", "芝加哥"], ["lax", "洛杉矶"],
    ["sjc", "圣何塞"], ["phx", "凤凰城"], ["sea", "西雅图"], ["iad", "弗吉尼亚"],
    ["pdx", "俄勒冈"], ["bom", "孟买"], ["del", "德里"], ["hyd", "海得拉巴"],
    ["maa", "金奈"], ["pnq", "浦那"], ["wuh", "武汉"], ["jp", "日本"],
    ["kr", "韩国"], ["sg", "新加坡"], ["hk", "香港"], ["tw", "台湾"],
    ["my", "马来西亚"], ["id", "印度尼西亚"], ["in", "印度"], ["th", "泰国"],
    ["vn", "越南"], ["ph", "菲律宾"], ["us", "美国"], ["ca", "加拿大"],
    ["mx", "墨西哥"], ["br", "巴西"], ["cl", "智利"], ["co", "哥伦比亚"],
    ["de", "德国"], ["fr", "法国"], ["nl", "荷兰"], ["uk", "英国"],
    ["gb", "英国"], ["ie", "爱尔兰"], ["se", "瑞典"], ["no", "挪威"],
    ["fi", "芬兰"], ["dk", "丹麦"], ["pl", "波兰"], ["it", "意大利"],
    ["es", "西班牙"], ["pt", "葡萄牙"], ["ch", "瑞士"], ["at", "奥地利"],
    ["be", "比利时"], ["cz", "捷克"], ["hu", "匈牙利"], ["gr", "希腊"],
    ["tr", "土耳其"], ["au", "澳大利亚"], ["nz", "新西兰"], ["cn", "中国"],
    ["ae", "阿联酋"], ["sa", "沙特"], ["qa", "卡塔尔"], ["il", "以色列"],
    ["za", "南非"], ["eg", "埃及"], ["ke", "肯尼亚"],
  ];

  const PROTO_MAP = [
    ["hysteria2", "hy2"], ["hysteria", "hy"],
    ["tuic", "tuic"], ["anytls", "atls"],
    ["trojan", "tr"], ["vmess", "vm"], ["vless", "vl"],
    ["shadowsocks", "ss"], ["snell", "snell"], ["wireguard", "wg"], ["socks", "socks"],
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
      if (/^[a-z]+$/.test(nk) && nk.length <= 3) {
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
    const key = `${groupKey}|${host}`;
    if (!vpsMap.has(key)) {
      const next = (cityCounters.get(groupKey) || 0) + 1;
      cityCounters.set(groupKey, next);
      vpsMap.set(key, next);
    }
    return vpsMap.get(key);
  };

  return proxies.map((p) => {
    if (!p) return p;
    p.flag = false;
    const serverRaw = p.server ? String(p.server).toLowerCase() : "";
    const host = getHost(p.server);
    const cleanName = p.name ? String(p.name).replace(/[\uD800-\uDBFF][\uDC00-\uDFFF]|\u2705|\u270A|\u2122|\uFE0F/g, "").trim() : "";
    const lowerName = cleanName.toLowerCase();
    // 架构标识：原名称含 ARM/AMD 时保留 (词界匹配, 两者都有取先出现的)
    let archTag = "";
    const armMatch = lowerName.match(/(^|[^a-z])arm(?![a-z])/);
    const amdMatch = lowerName.match(/(^|[^a-z])amd(?![a-z])/);
    if (armMatch && amdMatch) archTag = armMatch.index < amdMatch.index ? "-ARM" : "-AMD";
    else if (armMatch) archTag = "-ARM";
    else if (amdMatch) archTag = "-AMD";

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
      p.name = `GCP-俄勒冈-${proto}${v6Tag}${archTag}-${num}`;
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
    p.name = `${provider}-${location}-${proto}${v6Tag}${archTag}-${num}`;
    return p;
  });
}
