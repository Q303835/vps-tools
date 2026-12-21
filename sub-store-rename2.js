function operator(proxies) {
  // 1. 安全检查
  if (!Array.isArray(proxies)) return [];
  
  const vpsMap = {};       // 核心：基于底层真实 IP/域名 进行同机多协议编号对齐
  const cityCounters = {};  // 核心：记录每个城市当前分配到第几台独立物理机器了

  // 厂家识别表
  const PROVIDER_MAP = {
    "gcp": "GCP", "google": "GCP",
    "aws": "AWS", "amazon": "AWS",
    "azure": "Azure", "微软": "Azure",
    "oracle": "Oracle", "甲骨文": "Oracle",
    "do": "DO", "digitalocean": "DO",
    "vultr": "Vultr",
    "linode": "Linode", "akamai": "Linode",
    "hetzner": "Hetzner",
    "ovh": "OVH",
    "bwh": "搬瓦工", "bandwagon": "搬瓦工",
    "dmit": "DMIT",
    "rn": "RackNerd", "racknerd": "RackNerd",
    "cc": "CloudCone", "cloudcone": "CloudCone",
    "kurun": "Kurun",
    "aliyun": "阿里云", "alibaba": "阿里云",
    "tencent": "腾讯云",
    "cf": "CF", "cloudflare": "CF", "workers": "CF", "pages": "CF"
  };

  // 地区精准识别顺序表
  const KEYS_PRIORITY = [
    // 云厂商区域代码 (Oracle/Azure/AWS/GCP, 长词优先)
    "ap-tokyo-1", "ap-osaka-1", "ap-chuncheon-1", "ap-seoul-1",
    "ap-singapore-1", "ap-kulai-1", "ap-kulai-2", "ap-batam-1",
    "ap-sydney-1", "ap-melbourne-1", "ap-mumbai-1", "ap-hyderabad-1",
    "us-sanjose-1", "us-phoenix-1", "us-ashburn-1", "us-chicago-1",
    "eu-frankfurt-1", "eu-amsterdam-1", "eu-paris-1", "eu-marseille-1",
    "eu-milan-1", "eu-madrid-1", "eu-stockholm-1", "eu-zurich-1",
    "uk-london-1", "ca-toronto-1", "ca-montreal-1", "sa-saopaulo-1",
    "sa-santiago-1", "sa-bogota-1", "me-dubai-1", "me-jeddah-1",
    "me-abudhabi-1", "me-riyadh-1", "il-jerusalem-1", "af-johannesburg-1",
    "southeastasia", "eastasia", "japaneast", "japanwest",
    "koreacentral", "koreasouth", "indonesiacentral", "malaysiawest",
    "centralindia", "southindia", "westindia", "westus2",
    "westus3", "eastus2", "eastus", "northcentralus",
    "southcentralus", "centralus", "swedencentral", "switzerlandnorth",
    "switzerlandwest", "germanywestcentral", "francecentral", "uksouth",
    "northeurope", "westeurope", "polandcentral", "italynorth",
    "spaincentral", "norwayeast", "qatarcentral", "israelcentral",
    "uaenorth", "uaecentral", "australiasoutheast", "australiaeast",
    "newzealandnorth", "canadacentral", "canadaeast", "brazilsouth",
    "chilecentral", "mexicocentral", "southafricanorth", "ap-northeast-1",
    "ap-northeast-2", "ap-northeast-3", "ap-southeast-1", "ap-southeast-2",
    "ap-southeast-3", "ap-southeast-4", "ap-southeast-5", "ap-east-1",
    "ap-south-1", "ap-south-2", "eu-west-1", "eu-west-2",
    "eu-west-3", "eu-central-1", "eu-central-2", "eu-north-1",
    "eu-south-1", "eu-south-2", "us-east-1", "us-west-1",
    "us-west-2", "asia-northeast1", "asia-northeast2", "asia-northeast3",
    "asia-east1", "asia-east2", "asia-southeast1", "asia-southeast2",
    "asia-south1", "asia-south2", "australia-southeast1", "australia-southeast2",
    "europe-west1", "europe-west2", "europe-west3", "europe-west4",
    "europe-west6", "europe-west8", "europe-west9", "europe-north1",
    "europe-central2", "europe-southwest1", "us-west1", "us-central1",
    "us-east1", "us-east4", "southamerica-east1",
    // 亚洲城市
    "tokyo", "东京", "osaka", "大阪", "jposaka", "jpwest",
    "chuncheon", "春川", "seoul", "首尔",
    "hongkong", "香港", "taipei", "台北", "singapore", "新加坡",
    "mumbai", "孟买", "bangalore", "班加罗尔",
    "kualalumpur", "吉隆坡", "manila", "马尼拉", "bangkok", "曼谷",
    // 欧美澳城市
    "seattle", "西雅图", "sanjose", "圣何塞", "losangeles", "洛杉矶", "chicago", "芝加哥", "newyork", "纽约", "phoenix", "凤凰城", "ashburn", "阿什本", "oregon", "俄勒冈",
    "london", "伦敦", "frankfurt", "法兰克福", "paris", "巴黎", "marseille", "马赛",
    "amsterdam", "阿姆斯特丹", "stockholm", "斯德哥尔摩", "zurich", "苏黎世",
    "sydney", "悉尼", "melbourne", "墨尔本",
    "toronto", "多伦多", "montreal", "蒙特利尔", "saopaulo", "圣保罗", "dubai", "迪拜",
    
    // 新增地区 (巴淡/古来/雅加达/浦那/华沙/米兰等)
    "batam", "巴淡", "kulai", "古来", "jakarta", "雅加达",
    "indonesia", "印度尼西亚", "pune", "浦那", "warsaw", "华沙",
    "milan", "米兰", "madrid", "马德里", "doha", "多哈",
    "hyderabad", "海得拉巴", "chennai", "金奈", "wuhan", "武汉",
    "johannesburg", "约翰内斯堡", "auckland", "奥克兰", "santiago", "圣地亚哥",
    "bogota", "波哥大", "riyadh", "利雅得", "jeddah", "吉达",
    "abudhabi", "阿布扎比", "capetown", "开普敦", "oslo", "奥斯陆",
    "geneva", "日内瓦", "helsinki", "赫尔辛基", "brussels", "布鲁塞尔",
    "vienna", "维也纳", "prague", "布拉格", "budapest", "布达佩斯",
    "dublin", "都柏林", "lisbon", "里斯本", "athens", "雅典",
    "istanbul", "伊斯坦布尔", "cairo", "开罗", "nairobi", "内罗毕",
    "delhi", "德里", "dhaka", "达卡", "karachi", "卡拉奇",
    "hanoi", "河内", "perth", "珀斯", "brisbane", "布里斯班",
    "vancouver", "温哥华", "mexicocity", "墨西哥城", "lima", "利马",
    "buenosaires", "布宜诺斯艾利斯", "miami", "迈阿密", "dallas", "达拉斯",
    "denver", "丹佛", "atlanta", "亚特兰大", "boston", "波士顿",
    "virginia", "弗吉尼亚", "california", "加利福尼亚", "texas", "德州",
    "berlin", "柏林", "busan", "釜山",
    // 国家/地区长词
    "taiwan", "台湾", "unitedkingdom", "英国", "unitedstates", "美国",
    "japan", "日本", "korea", "韩国", "malaysia", "马来西亚", 
    "sweden", "瑞典", "germany", "德国", "france", "法国", "netherlands", "荷兰",
    "australia", "澳大利亚", "澳洲", "canada", "加拿大", 
    "india", "印度", "philippines", "菲律宾", "thailand", "泰国", "vietnam", "越南",
    
    // 两个字母的缩写必须放在最后！
    "jp", "us", "de", "se", "in", "kr", "uk", "gb", "hk", "sg", "my", "tw", "fr", "nl", "au", "ca"
  ];

  // 【全新优化】对接主机命名规范：国家代码-城市缩写 (如 DE-frankfurt, HK 去重)
  const NAME_MAP = {
    "ap-tokyo-1": "JP-tyo", "ap-osaka-1": "JP-osaka", "ap-chuncheon-1": "KR-chuncheon",
    "ap-seoul-1": "KR-seoul", "ap-singapore-1": "SG", "ap-kulai-1": "MY-kulai",
    "ap-kulai-2": "MY-kulai", "ap-batam-1": "ID-batam", "ap-sydney-1": "AU-syd",
    "ap-melbourne-1": "AU-mel", "ap-mumbai-1": "IN-mumbai", "ap-hyderabad-1": "IN-hyderabad",
    "us-sanjose-1": "US-sanjose", "us-phoenix-1": "US-phoenix", "us-ashburn-1": "US-virginia",
    "us-chicago-1": "US-chicago", "eu-frankfurt-1": "DE-frankfurt", "eu-amsterdam-1": "NL-ams",
    "eu-paris-1": "FR-paris", "eu-marseille-1": "FR-mrs", "eu-milan-1": "IT-milan",
    "eu-madrid-1": "ES-madrid", "eu-stockholm-1": "SE-stockholm", "eu-zurich-1": "CH-zurich",
    "uk-london-1": "GB-lon", "ca-toronto-1": "CA-toronto", "ca-montreal-1": "CA-montreal",
    "sa-saopaulo-1": "BR-saopaulo", "sa-santiago-1": "CL-santiago", "sa-bogota-1": "CO-bogota",
    "me-dubai-1": "AE-dubai", "me-jeddah-1": "SA-jeddah", "me-abudhabi-1": "AE-abudhabi",
    "me-riyadh-1": "SA-riyadh", "il-jerusalem-1": "IL-jerusalem", "af-johannesburg-1": "ZA-johannesburg",
    "southeastasia": "SG", "eastasia": "HK", "japaneast": "JP-tyo",
    "japanwest": "JP-osaka", "koreacentral": "KR-seoul", "koreasouth": "KR-busan",
    "indonesiacentral": "ID-jakarta", "malaysiawest": "MY", "centralindia": "IN-pune",
    "southindia": "IN-chennai", "westindia": "IN-mumbai", "westus2": "US-seattle",
    "westus3": "US-phoenix", "eastus2": "US-east", "eastus": "US-east",
    "northcentralus": "US-chicago", "southcentralus": "US-texas", "centralus": "US-chicago",
    "swedencentral": "SE", "switzerlandnorth": "CH-zurich", "switzerlandwest": "CH-geneva",
    "germanywestcentral": "DE-frankfurt", "francecentral": "FR-paris", "uksouth": "GB-lon",
    "northeurope": "IE", "westeurope": "NL", "polandcentral": "PL-warsaw",
    "italynorth": "IT-milan", "spaincentral": "ES-madrid", "norwayeast": "NO-oslo",
    "qatarcentral": "QA-doha", "israelcentral": "IL-telaviv", "uaenorth": "AE-dubai",
    "uaecentral": "AE-abudhabi", "australiasoutheast": "AU-mel", "australiaeast": "AU-syd",
    "newzealandnorth": "NZ-auckland", "canadacentral": "CA-toronto", "canadaeast": "CA-montreal",
    "brazilsouth": "BR-saopaulo", "chilecentral": "CL-santiago", "mexicocentral": "MX",
    "southafricanorth": "ZA-johannesburg", "ap-northeast-1": "JP-tyo", "ap-northeast-2": "KR-seoul",
    "ap-northeast-3": "JP-osaka", "ap-southeast-1": "SG", "ap-southeast-2": "AU-syd",
    "ap-southeast-3": "ID-jakarta", "ap-southeast-4": "AU-mel", "ap-southeast-5": "MY",
    "ap-east-1": "HK", "ap-south-1": "IN-mumbai", "ap-south-2": "IN-hyderabad",
    "eu-west-1": "IE", "eu-west-2": "GB-lon", "eu-west-3": "FR-paris",
    "eu-central-1": "DE-frankfurt", "eu-central-2": "CH-zurich", "eu-north-1": "SE-stockholm",
    "eu-south-1": "IT-milan", "eu-south-2": "ES-madrid", "us-east-1": "US-virginia",
    "us-west-1": "US-california", "us-west-2": "US-oregon", "asia-northeast1": "JP-tyo",
    "asia-northeast2": "JP-osaka", "asia-northeast3": "KR-seoul", "asia-east1": "TW",
    "asia-east2": "HK", "asia-southeast1": "SG", "asia-southeast2": "ID-jakarta",
    "asia-south1": "IN-mumbai", "asia-south2": "IN-delhi", "australia-southeast1": "AU-syd",
    "australia-southeast2": "AU-mel", "europe-west1": "BE", "europe-west2": "GB-lon",
    "europe-west3": "DE-frankfurt", "europe-west4": "NL", "europe-west6": "CH-zurich",
    "europe-west8": "IT-milan", "europe-west9": "FR-paris", "europe-north1": "FI",
    "europe-central2": "PL-warsaw", "europe-southwest1": "ES-madrid", "us-west1": "US-oregon",
    "us-central1": "US-iowa", "us-east1": "US-southcarolina", "us-east4": "US-virginia",
    "southamerica-east1": "BR-saopaulo",
    // --- 亚洲 ---
    "tokyo": "JP-tyo", "东京": "JP-tyo", "osaka": "JP-osaka", "大阪": "JP-osaka", "jposaka": "JP-osaka", "jpwest": "JP-osaka", "japan": "JP", "日本": "JP", "jp": "JP",
    "hongkong": "HK", "香港": "HK", "hk": "HK",
    "taiwan": "TW", "台湾": "TW", "taipei": "TW", "台北": "TW", "tw": "TW",
    "singapore": "SG", "新加坡": "SG", "sg": "SG",
    "chuncheon": "KR-chuncheon", "春川": "KR-chuncheon", "seoul": "KR-seoul", "首尔": "KR-seoul", "korea": "KR", "韩国": "KR", "kr": "KR",
    "malaysia": "MY", "马来西亚": "MY", "kualalumpur": "MY", "吉隆坡": "MY", "my": "MY",
    "india": "IN", "印度": "IN", "mumbai": "IN-mumbai", "孟买": "IN-mumbai", "bangalore": "IN-blr", "班加罗尔": "IN-blr", "in": "IN",
    "philippines": "PH", "菲律宾": "PH", "manila": "PH-manila", "马尼拉": "PH-manila",
    "thailand": "TH", "泰国": "TH", "bangkok": "TH-bkk", "曼谷": "TH-bkk",
    "vietnam": "VN", "越南": "VN",
    
    // --- 欧洲 ---
    "london": "GB-lon", "伦敦": "GB-lon", "unitedkingdom": "GB", "英国": "GB", "uk": "GB", "gb": "GB",
    "frankfurt": "DE-frankfurt", "法兰克福": "DE-frankfurt", "germany": "DE", "德国": "DE", "de": "DE",
    "paris": "FR-paris", "巴黎": "FR-paris", "marseille": "FR-mrs", "马赛": "FR-mrs", "france": "FR", "法国": "FR", "fr": "FR",
    "amsterdam": "NL-ams", "阿姆斯特丹": "NL-ams", "netherlands": "NL", "荷兰": "NL", "nl": "NL",
    "stockholm": "SE-stockholm", "斯德哥尔摩": "SE-stockholm", "sweden": "SE", "瑞典": "SE", "se": "SE",
    "zurich": "CH-zurich", "苏黎世": "CH-zurich",
    
    // --- 美洲 ---
    "seattle": "US-seattle", "西雅图": "US-seattle", "sanjose": "US-sanjose", "圣何塞": "US-sanjose", "losangeles": "US-la", "洛杉矶": "US-la", 
    "chicago": "US-chicago", "芝加哥": "US-chicago", "newyork": "US-ny", "纽约": "US-ny", "phoenix": "US-phoenix", "凤凰城": "US-phoenix", 
    "ashburn": "US-virginia", "阿什本": "US-virginia", "oregon": "US-oregon", "俄勒冈": "US-oregon",
    "unitedstates": "US", "美国": "US", "us": "US",
    "canada": "CA", "加拿大": "CA", "toronto": "CA-toronto", "多伦多": "CA-toronto", "montreal": "CA-montreal", "蒙特利尔": "CA-montreal", "ca": "CA",
    "saopaulo": "BR-saopaulo", "圣保罗": "BR-saopaulo",
    
    // --- 澳洲及中东 ---
    "australia": "AU", "澳大利亚": "AU", "澳洲": "AU", "sydney": "AU-syd", "悉尼": "AU-syd", "melbourne": "AU-mel", "墨尔本": "AU-mel", "au": "AU",
    "dubai": "AE-dubai", "迪拜": "AE-dubai",
    "batam": "ID-batam", "巴淡": "ID-batam", "kulai": "MY-kulai", "古来": "MY-kulai", "jakarta": "ID-jakarta", "雅加达": "ID-jakarta",
    "indonesia": "ID", "印度尼西亚": "ID", "pune": "IN-pune", "浦那": "IN-pune", "warsaw": "PL-warsaw", "华沙": "PL-warsaw",
    "milan": "IT-milan", "米兰": "IT-milan", "madrid": "ES-madrid", "马德里": "ES-madrid", "doha": "QA-doha", "多哈": "QA-doha",
    "hyderabad": "IN-hyderabad", "海得拉巴": "IN-hyderabad", "chennai": "IN-chennai", "金奈": "IN-chennai", "wuhan": "CN-wuhan", "武汉": "CN-wuhan",
    "johannesburg": "ZA-johannesburg", "约翰内斯堡": "ZA-johannesburg", "auckland": "NZ-auckland", "奥克兰": "NZ-auckland", "santiago": "CL-santiago", "圣地亚哥": "CL-santiago",
    "bogota": "CO-bogota", "波哥大": "CO-bogota", "riyadh": "SA-riyadh", "利雅得": "SA-riyadh", "jeddah": "SA-jeddah", "吉达": "SA-jeddah",
    "abudhabi": "AE-abudhabi", "阿布扎比": "AE-abudhabi", "capetown": "ZA-capetown", "开普敦": "ZA-capetown", "oslo": "NO-oslo", "奥斯陆": "NO-oslo",
    "geneva": "CH-geneva", "日内瓦": "CH-geneva", "helsinki": "FI-helsinki", "赫尔辛基": "FI-helsinki", "brussels": "BE-brussels", "布鲁塞尔": "BE-brussels",
    "vienna": "AT-vienna", "维也纳": "AT-vienna", "prague": "CZ-prague", "布拉格": "CZ-prague", "budapest": "HU-budapest", "布达佩斯": "HU-budapest",
    "dublin": "IE-dublin", "都柏林": "IE-dublin", "lisbon": "PT-lisbon", "里斯本": "PT-lisbon", "athens": "GR-athens", "雅典": "GR-athens",
    "istanbul": "TR-istanbul", "伊斯坦布尔": "TR-istanbul", "cairo": "EG-cairo", "开罗": "EG-cairo", "nairobi": "KE-nairobi", "内罗毕": "KE-nairobi",
    "delhi": "IN-delhi", "德里": "IN-delhi", "dhaka": "BD-dhaka", "达卡": "BD-dhaka", "karachi": "PK-karachi", "卡拉奇": "PK-karachi",
    "hanoi": "VN-hanoi", "河内": "VN-hanoi", "perth": "AU-perth", "珀斯": "AU-perth", "brisbane": "AU-brisbane", "布里斯班": "AU-brisbane",
    "vancouver": "CA-vancouver", "温哥华": "CA-vancouver", "mexicocity": "MX-mexicocity", "墨西哥城": "MX-mexicocity", "lima": "PE-lima", "利马": "PE-lima",
    "buenosaires": "AR-buenosaires", "布宜诺斯艾利斯": "AR-buenosaires", "miami": "US-miami", "迈阿密": "US-miami", "dallas": "US-dallas", "达拉斯": "US-dallas",
    "denver": "US-denver", "丹佛": "US-denver", "atlanta": "US-atlanta", "亚特兰大": "US-atlanta", "boston": "US-boston", "波士顿": "US-boston",
    "virginia": "US-virginia", "弗吉尼亚": "US-virginia", "california": "US-california", "加利福尼亚": "US-california", "texas": "US-texas", "德州": "US-texas",
    "berlin": "DE-berlin", "柏林": "DE-berlin", "busan": "KR-busan", "釜山": "KR-busan"
  };

  // 核心协议类型提取表
  const PROTOCOLS = ["hysteria2", "hy2", "hysteria", "anytls", "tuic", "tu5", "trojan", "vmess", "vless", "shadowsocks", "wireguard", "socks", "vm", "vl", "ss"];

  return proxies.map(p => {
    p.flag = false; // 1. 全局禁用 Sub-Store 内置国旗，彻底移除任何海盗旗 🏴‍☠️
    if (!p) return p;

    // 提取并清理底层的服务器网络地址和原始名称
    let serverAddr = p.server ? p.server.toLowerCase() : "";
    let cleanName = p.name ? p.name.replace(/[\uD800-\uDBFF][\uDC00-\uDFFF]|\u2705|\u270A|\u2122/g, '').trim() : "";
    let lowerName = cleanName.toLowerCase();
    
    // --- 2. 【最高优先级】免费机底层地址硬拦截补丁 ---
    if (
      lowerName.indexOf("us-free") !== -1 || 
      lowerName.indexOf("usfree") !== -1 ||
      serverAddr.indexOf("gcp.123690.app") !== -1 ||
      serverAddr.indexOf("35.212.") === 0 ||
      serverAddr.indexOf("34.3.") === 0
    ) {
      let host = serverAddr.startsWith('[') ? serverAddr.slice(1, serverAddr.indexOf(']')) : ((serverAddr.match(/:/g) || []).length > 1 ? serverAddr : serverAddr.split(':')[0]);
      if (host && !vpsMap[host]) {
        // 同步修改这里的内置统计键名
        cityCounters["GCP-US-oregon"] = (cityCounters["GCP-US-oregon"] || 0) + 1;
        vpsMap[host] = cityCounters["GCP-US-oregon"];
      }
      let currentVpsNum = vpsMap[host] || 1;

      let resProto = "proxy";
      for (let proto of PROTOCOLS) {
        if (lowerName.indexOf(proto) !== -1 || (p.type && p.type.toLowerCase().indexOf(proto) !== -1)) {
          resProto = proto.replace("hysteria2", "hy2").replace("hysteria", "hy").replace("anytls", "atls").replace("trojan", "tr").replace("shadowsocks", "ss").replace("wireguard", "wg").replace("vless", "vl").replace("vmess", "vm").replace("tu5", "tuic");
          break;
        }
      }
      let v6Tag = (serverAddr.indexOf(":") !== -1) ? "-v6" : "";

      p.name = "GCP-US-oregon-" + resProto + v6Tag + "-" + currentVpsNum;
      return p;
    }

    // --- 3. 提取厂商 ---
    let resProvider = "Other";
    for (let key in PROVIDER_MAP) {
      const hit = key.length <= 2
        ? new RegExp(`(^|[^a-z])${key}([^a-z]|$)`).test(lowerName)
        : lowerName.indexOf(key) !== -1;
      if (hit) {
        resProvider = PROVIDER_MAP[key];
        break;
      }
    }

    // --- 4. 提取地区代码 (替换为英文/代码格式) ---
    let resLocation = "Unknown";
    for (var i = 0; i < KEYS_PRIORITY.length; i++) {
      var key = KEYS_PRIORITY[i];
      const hit = /^[a-z]{2}$/.test(key)
        ? new RegExp(`(^|[^a-z])${key}([^a-z]|$)`).test(lowerName)
        : lowerName.indexOf(key) !== -1;
      if (hit) {
        resLocation = NAME_MAP[key];
        break; 
      }
    }

    // --- 5. 提取协议简称 ---
    let resProtocol = "proxy";
    for (let proto of PROTOCOLS) {
      if (lowerName.indexOf(proto) !== -1 || (p.type && p.type.toLowerCase().indexOf(proto) !== -1)) {
        resProtocol = proto.replace("hysteria2", "hy2").replace("hysteria", "hy").replace("anytls", "atls").replace("trojan", "tr").replace("shadowsocks", "ss").replace("wireguard", "wg").replace("vless", "vl").replace("vmess", "vm").replace("tu5", "tuic");
        break;
      }
    }

    // --- 6. IPv6 动态检测 ---
    let v6Tag = (serverAddr.indexOf(":") !== -1) ? "-v6" : "";

    // --- 7. 【核心高阶设计】按真实物理主机 IP 进行同机多协议编号精准对齐 ---
    let host = serverAddr.startsWith('[') ? serverAddr.slice(1, serverAddr.indexOf(']')) : ((serverAddr.match(/:/g) || []).length > 1 ? serverAddr : serverAddr.split(':')[0]); 
    let vpsGroupKey = resProvider + "-" + resLocation; // 统计分组依据，如 "Oracle-KR-chuncheon"
    
    if (host && !vpsMap[host]) {
      cityCounters[vpsGroupKey] = (cityCounters[vpsGroupKey] || 0) + 1;
      vpsMap[host] = cityCounters[vpsGroupKey]; 
    }
    let currentVpsNum = vpsMap[host] || 1; 

    // --- 8. 组装最终纯文本名称（无任何旗帜与杂质干扰） ---
    // 最终输出格式：[厂商]-[国家]-[城市]-[协议]-[编号] (如 Oracle-DE-frankfurt-vl-1)
    p.name = resProvider + "-" + resLocation + "-" + resProtocol + v6Tag + "-" + currentVpsNum;

    return p;
  });
}