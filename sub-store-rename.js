function operator(proxies) {
  // 1. 安全检查
  if (!Array.isArray(proxies)) return [];
  
  const vpsMap = {};       // 核心：基于底层真实 IP/域名 进行同机多协议编号对齐
  const cityCounters = {};  // 核心：记录每个城市当前分配到第几台独立物理机器了

  // 厂家识别表（涵盖御三家、主流VPS及国内出海大厂）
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

  // 地区精准识别顺序表（手动调整顺序，长词/高精准词靠前，缩写靠后防止误伤）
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
    "seattle", "西雅图", "sanjose", "圣何塞", "losangeles", "洛杉矶", "chicago", "芝加哥", "newyork", "纽约", "phoenix", "凤凰城", "ashburn", "阿什本",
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
    "oregon", "俄勒冈", "berlin", "柏林", "busan", "釜山",
    // 国家/地区长词
    "taiwan", "台湾", "unitedkingdom", "英国", "unitedstates", "美国",
    "japan", "日本", "korea", "韩国", "malaysia", "马来西亚", 
    "sweden", "瑞典", "germany", "德国", "france", "法国", "netherlands", "荷兰",
    "australia", "澳大利亚", "澳洲", "canada", "加拿大", 
    "india", "印度", "philippines", "菲律宾", "thailand", "泰国", "vietnam", "越南",
    
    // 两个字母的缩写必须放在最后！
    "jp", "us", "de", "se", "in", "kr", "uk", "gb", "hk", "sg", "my", "tw", "fr", "nl", "au", "ca"
  ];

  // 统一汉化名称表
  const NAME_MAP = {
    "ap-tokyo-1": "东京", "ap-osaka-1": "大阪", "ap-chuncheon-1": "春川",
    "ap-seoul-1": "首尔", "ap-singapore-1": "新加坡", "ap-kulai-1": "古来",
    "ap-kulai-2": "古来", "ap-batam-1": "巴淡", "ap-sydney-1": "悉尼",
    "ap-melbourne-1": "墨尔本", "ap-mumbai-1": "孟买", "ap-hyderabad-1": "海得拉巴",
    "us-sanjose-1": "圣何塞", "us-phoenix-1": "凤凰城", "us-ashburn-1": "阿什本",
    "us-chicago-1": "芝加哥", "eu-frankfurt-1": "法兰克福", "eu-amsterdam-1": "阿姆斯特丹",
    "eu-paris-1": "巴黎", "eu-marseille-1": "马赛", "eu-milan-1": "米兰",
    "eu-madrid-1": "马德里", "eu-stockholm-1": "斯德哥尔摩", "eu-zurich-1": "苏黎世",
    "uk-london-1": "伦敦", "ca-toronto-1": "多伦多", "ca-montreal-1": "蒙特利尔",
    "sa-saopaulo-1": "圣保罗", "sa-santiago-1": "圣地亚哥", "sa-bogota-1": "波哥大",
    "me-dubai-1": "迪拜", "me-jeddah-1": "吉达", "me-abudhabi-1": "阿布扎比",
    "me-riyadh-1": "利雅得", "il-jerusalem-1": "耶路撒冷", "af-johannesburg-1": "约翰内斯堡",
    "southeastasia": "新加坡", "eastasia": "香港", "japaneast": "东京",
    "japanwest": "大阪", "koreacentral": "首尔", "koreasouth": "釜山",
    "indonesiacentral": "雅加达", "malaysiawest": "吉隆坡", "centralindia": "浦那",
    "southindia": "金奈", "westindia": "孟买", "westus2": "西雅图",
    "westus3": "凤凰城", "eastus2": "美东", "eastus": "美东",
    "northcentralus": "芝加哥", "southcentralus": "德州", "centralus": "芝加哥",
    "swedencentral": "瑞典", "switzerlandnorth": "苏黎世", "switzerlandwest": "日内瓦",
    "germanywestcentral": "法兰克福", "francecentral": "巴黎", "uksouth": "伦敦",
    "northeurope": "爱尔兰", "westeurope": "荷兰", "polandcentral": "华沙",
    "italynorth": "米兰", "spaincentral": "马德里", "norwayeast": "奥斯陆",
    "qatarcentral": "多哈", "israelcentral": "特拉维夫", "uaenorth": "迪拜",
    "uaecentral": "阿布扎比", "australiasoutheast": "墨尔本", "australiaeast": "悉尼",
    "newzealandnorth": "奥克兰", "canadacentral": "多伦多", "canadaeast": "蒙特利尔",
    "brazilsouth": "圣保罗", "chilecentral": "圣地亚哥", "mexicocentral": "墨西哥",
    "southafricanorth": "约翰内斯堡", "ap-northeast-1": "东京", "ap-northeast-2": "首尔",
    "ap-northeast-3": "大阪", "ap-southeast-1": "新加坡", "ap-southeast-2": "悉尼",
    "ap-southeast-3": "雅加达", "ap-southeast-4": "墨尔本", "ap-southeast-5": "吉隆坡",
    "ap-east-1": "香港", "ap-south-1": "孟买", "ap-south-2": "海得拉巴",
    "eu-west-1": "爱尔兰", "eu-west-2": "伦敦", "eu-west-3": "巴黎",
    "eu-central-1": "法兰克福", "eu-central-2": "苏黎世", "eu-north-1": "斯德哥尔摩",
    "eu-south-1": "米兰", "eu-south-2": "马德里", "us-east-1": "弗吉尼亚",
    "us-west-1": "加利福尼亚", "us-west-2": "俄勒冈", "asia-northeast1": "东京",
    "asia-northeast2": "大阪", "asia-northeast3": "首尔", "asia-east1": "台湾",
    "asia-east2": "香港", "asia-southeast1": "新加坡", "asia-southeast2": "雅加达",
    "asia-south1": "孟买", "asia-south2": "德里", "australia-southeast1": "悉尼",
    "australia-southeast2": "墨尔本", "europe-west1": "比利时", "europe-west2": "伦敦",
    "europe-west3": "法兰克福", "europe-west4": "荷兰", "europe-west6": "苏黎世",
    "europe-west8": "米兰", "europe-west9": "巴黎", "europe-north1": "芬兰",
    "europe-central2": "华沙", "europe-southwest1": "马德里", "us-west1": "俄勒冈",
    "us-central1": "艾奥瓦", "us-east1": "南卡罗来纳", "us-east4": "弗吉尼亚",
    "southamerica-east1": "圣保罗",
    // --- 亚洲 ---
    "tokyo": "东京", "东京": "东京", "osaka": "大阪", "大阪": "大阪", "jposaka": "大阪", "jpwest": "大阪", "japan": "日本", "日本": "日本", "jp": "日本",
    "hongkong": "香港", "香港": "香港", "hk": "香港",
    "taiwan": "台湾", "台湾": "台湾", "taipei": "台湾", "台北": "台湾", "tw": "台湾",
    "singapore": "新加坡", "新加坡": "新加坡", "sg": "新加坡",
    "chuncheon": "春川", "春川": "春川", "seoul": "首尔", "首尔": "首尔", "korea": "春川", "韩国": "春川", "kr": "春川", // 韩国特判统一为春川
    "malaysia": "马来西亚", "马来西亚": "马来西亚", "kualalumpur": "马来西亚", "吉隆坡": "马来西亚", "my": "马来西亚",
    "india": "印度", "印度": "印度", "mumbai": "孟买", "孟买": "孟买", "bangalore": "班加罗尔", "班加罗尔": "班加罗尔", "in": "印度",
    "philippines": "菲律宾", "菲律宾": "菲律宾", "manila": "菲律宾", "马尼拉": "菲律宾",
    "thailand": "泰国", "泰国": "泰国", "bangkok": "泰国", "曼谷": "泰国",
    "vietnam": "越南", "越南": "越南",
    
    // --- 欧洲 ---
    "london": "英国", "伦敦": "英国", "unitedkingdom": "英国", "英国": "英国", "uk": "英国", "gb": "英国",
    "frankfurt": "法兰克福", "法兰克福": "法兰克福", "germany": "德国", "德国": "德国", "de": "德国",
    "paris": "法国", "巴黎": "法国", "marseille": "法国", "马赛": "法国", "france": "法国", "法国": "法国", "fr": "法国",
    "amsterdam": "荷兰", "阿姆斯特丹": "荷兰", "netherlands": "荷兰", "荷兰": "荷兰", "nl": "荷兰",
    "stockholm": "斯德哥尔摩", "斯德哥尔摩": "斯德哥尔摩", "sweden": "瑞典", "瑞典": "瑞典", "se": "瑞典",
    "zurich": "瑞士", "苏黎世": "瑞士",
    
    // --- 美洲 ---
    "seattle": "西雅图", "西雅图": "西雅图", "sanjose": "圣何塞", "圣何塞": "圣何塞", "losangeles": "洛杉矶", "洛杉矶": "洛杉矶", 
    "chicago": "芝加哥", "芝加哥": "芝加哥", "newyork": "纽约", "纽约": "纽约", "phoenix": "凤凰城", "凤凰城": "凤凰城", "ashburn": "阿什本", "阿什本": "阿什本",
    "unitedstates": "美国", "美国": "美国", "us": "美国",
    "canada": "加拿大", "加拿大": "加拿大", "toronto": "加拿大", "多伦多": "加拿大", "montreal": "加拿大", "蒙特利尔": "加拿大", "ca": "加拿大",
    "saopaulo": "巴西", "圣保罗": "巴西",
    
    // --- 澳洲及中东 ---
    "australia": "澳大利亚", "澳大利亚": "澳大利亚", "澳洲": "澳大利亚", "sydney": "悉尼", "悉尼": "悉尼", "melbourne": "墨尔本", "墨尔本": "墨尔本", "au": "澳大利亚",
    "dubai": "迪拜", "迪拜": "迪拜",
    "batam": "巴淡", "巴淡": "巴淡", "kulai": "古来", "古来": "古来", "jakarta": "雅加达", "雅加达": "雅加达",
    "indonesia": "印度尼西亚", "印度尼西亚": "印度尼西亚", "pune": "浦那", "浦那": "浦那", "warsaw": "华沙", "华沙": "华沙",
    "milan": "米兰", "米兰": "米兰", "madrid": "马德里", "马德里": "马德里", "doha": "多哈", "多哈": "多哈",
    "hyderabad": "海得拉巴", "海得拉巴": "海得拉巴", "chennai": "金奈", "金奈": "金奈", "wuhan": "武汉", "武汉": "武汉",
    "johannesburg": "约翰内斯堡", "约翰内斯堡": "约翰内斯堡", "auckland": "奥克兰", "奥克兰": "奥克兰", "santiago": "圣地亚哥", "圣地亚哥": "圣地亚哥",
    "bogota": "波哥大", "波哥大": "波哥大", "riyadh": "利雅得", "利雅得": "利雅得", "jeddah": "吉达", "吉达": "吉达",
    "abudhabi": "阿布扎比", "阿布扎比": "阿布扎比", "capetown": "开普敦", "开普敦": "开普敦", "oslo": "奥斯陆", "奥斯陆": "奥斯陆",
    "geneva": "日内瓦", "日内瓦": "日内瓦", "helsinki": "赫尔辛基", "赫尔辛基": "赫尔辛基", "brussels": "布鲁塞尔", "布鲁塞尔": "布鲁塞尔",
    "vienna": "维也纳", "维也纳": "维也纳", "prague": "布拉格", "布拉格": "布拉格", "budapest": "布达佩斯", "布达佩斯": "布达佩斯",
    "dublin": "都柏林", "都柏林": "都柏林", "lisbon": "里斯本", "里斯本": "里斯本", "athens": "雅典", "雅典": "雅典",
    "istanbul": "伊斯坦布尔", "伊斯坦布尔": "伊斯坦布尔", "cairo": "开罗", "开罗": "开罗", "nairobi": "内罗毕", "内罗毕": "内罗毕",
    "delhi": "德里", "德里": "德里", "dhaka": "达卡", "达卡": "达卡", "karachi": "卡拉奇", "卡拉奇": "卡拉奇",
    "hanoi": "河内", "河内": "河内", "perth": "珀斯", "珀斯": "珀斯", "brisbane": "布里斯班", "布里斯班": "布里斯班",
    "vancouver": "温哥华", "温哥华": "温哥华", "mexicocity": "墨西哥城", "墨西哥城": "墨西哥城", "lima": "利马", "利马": "利马",
    "buenosaires": "布宜诺斯艾利斯", "布宜诺斯艾利斯": "布宜诺斯艾利斯", "miami": "迈阿密", "迈阿密": "迈阿密", "dallas": "达拉斯", "达拉斯": "达拉斯",
    "denver": "丹佛", "丹佛": "丹佛", "atlanta": "亚特兰大", "亚特兰大": "亚特兰大", "boston": "波士顿", "波士顿": "波士顿",
    "virginia": "弗吉尼亚", "弗吉尼亚": "弗吉尼亚", "california": "加利福尼亚", "加利福尼亚": "加利福尼亚", "texas": "德州", "德州": "德州",
    "oregon": "俄勒冈", "俄勒冈": "俄勒冈", "berlin": "柏林", "柏林": "柏林", "busan": "釜山", "釜山": "釜山"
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
        cityCounters["gcp-俄勒冈"] = (cityCounters["gcp-俄勒冈"] || 0) + 1;
        vpsMap[host] = cityCounters["gcp-俄勒冈"];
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

      p.name = "GCP-俄勒冈-" + resProto + v6Tag + "-" + currentVpsNum;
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

    // --- 4. 提取中文城市/地区 ---
    let resLocation = "未知";
    for (var i = 0; i < KEYS_PRIORITY.length; i++) {
      var key = KEYS_PRIORITY[i];
      const hit = /^[a-z]{2}$/.test(key)
        ? new RegExp(`(^|[^a-z])${key}([^a-z]|$)`).test(lowerName)
        : lowerName.indexOf(key) !== -1;
      if (hit) {
        resLocation = NAME_MAP[key];
        break; // 匹配到高精准词后立刻拦截跳出，保证城市级精度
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
    let host = serverAddr.startsWith('[') ? serverAddr.slice(1, serverAddr.indexOf(']')) : ((serverAddr.match(/:/g) || []).length > 1 ? serverAddr : serverAddr.split(':')[0]); // 剥离端口，锁定物理 IP 或域名
    let vpsGroupKey = resProvider + "-" + resLocation; // 统计分组依据：如 "Oracle-春川"
    
    if (host && !vpsMap[host]) {
      // 如果这个 IP 之前没记录过，说明检测到该区域的一台新物理机，该城市机器计数加 1
      cityCounters[vpsGroupKey] = (cityCounters[vpsGroupKey] || 0) + 1;
      vpsMap[host] = cityCounters[vpsGroupKey]; // 为这台物理 VPS 永久绑定它的专属机器编号
    }
    let currentVpsNum = vpsMap[host] || 1; // 提取这台主机的真实数字代号

    // --- 8. 组装最终纯文本名称（无任何旗帜与杂质干扰） ---
    p.name = resProvider + "-" + resLocation + "-" + resProtocol + v6Tag + "-" + currentVpsNum;

    return p;
  });
}
