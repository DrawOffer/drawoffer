import Foundation

// 读简历动画里认得的技能和工具名（Web `reading/skillWords.ts`）。只用于这段动画，不写进用户资料；岗位匹配等业务用的是后端技能目录。
// 按整词匹配：前后还连着字母的不算（Vuex 不会取成 Vue，Redisson 不会取成 Redis）；没收录的词不显示。改词表时两边一起改。
extension ResumeReading {
    /// 大小写不同的写法也认
    private static let words = [
    // 后端与中间件
    "Java", "Python", "Golang", "Rust", "PHP", "Kotlin", "Scala", "C++", "C#", ".NET", "Node.js", "Spring", "Spring Boot", "SpringBoot", "Spring MVC",
    "Spring Cloud", "SpringCloud", "Spring Security", "MyBatis", "MyBatis-Plus", "Hibernate", "Netty", "GORM", "Django", "Flask", "FastAPI", "Celery", "NestJS",
    "Dubbo", "gRPC", "Protobuf", "Thrift", "GraphQL", "WebSocket", "MySQL", "MariaDB", "PostgreSQL", "SQL Server", "SQLite", "TiDB", "Redis", "Redisson",
    "Memcached", "Caffeine", "MongoDB", "HBase", "Cassandra", "Neo4j", "Elasticsearch", "OpenSearch", "ClickHouse", "StarRocks", "InfluxDB", "Milvus", "Qdrant",
    "MinIO", "Kafka", "RocketMQ", "RabbitMQ", "Nacos", "ZooKeeper", "etcd", "Hystrix", "Seata", "APISIX", "Istio", "Nginx", "OpenResty", "ShardingSphere", "XXL-JOB",
    "Flink", "Hadoop", "MapReduce", "Hive", "Grafana", "Prometheus", "SkyWalking", "Linux", "Docker", "Kubernetes", "Jenkins", "Maven", "Gradle",
    // 前端与客户端
    "JavaScript", "TypeScript", "HTML5", "CSS3", "jQuery", "React", "React.js", "React Native", "React Router", "Redux", "Zustand", "Next.js", "Vue", "Vue.js",
    "Vuex", "Pinia", "Vue Router", "Nuxt", "Angular", "Svelte", "Axios", "Ant Design", "Element Plus", "Element UI", "Tailwind CSS", "uni-app", "uniapp", "Flutter", "Electron",
    "Three.js", "WebGL", "ECharts", "Webpack", "Vite", "Android", "HarmonyOS", "SwiftUI",
    // 算法、数据与测试
    "PyTorch", "TensorFlow", "Keras", "scikit-learn", "sklearn", "NumPy", "Pandas", "OpenCV", "XGBoost", "LightGBM", "Transformer", "YOLO", "LangChain", "LlamaIndex",
    "vLLM", "Hugging Face", "Matplotlib", "MATLAB", "Tableau", "Power BI", "PowerBI", "SPSS", "Stata", "EViews", "FineBI", "Selenium", "JMeter", "Pytest", "Postman",
    // 设计、内容、工程与职能
    "Figma", "Axure", "XMind", "Photoshop", "Illustrator", "InDesign", "Lightroom", "After Effects", "Premiere Pro", "Final Cut Pro", "DaVinci Resolve", "CorelDRAW",
    "Blender", "Cinema 4D", "3ds Max", "SketchUp", "Rhino", "AutoCAD", "SolidWorks", "CATIA", "ANSYS", "Abaqus", "COMSOL", "LabVIEW", "Altium Designer", "STM32", "FPGA",
    "Verilog", "PowerPoint", "VLOOKUP", "Jira", "Visio", "Google Analytics", "剪映", "金蝶", "鸿蒙", "微信小程序", "数据透视表", "墨刀", "达芬奇调色",
    ]
    /// 本身是英文单词的名字：只认这一种写法，避免把 “excel at” 当成 Excel
    private static let exact = ["Excel", "Spark", "Gin", "Swift", "Premiere", "Sketch", "Git", "SAP", "ArcGIS", "Unity", "Unreal Engine", "Origin Pro", "SQL", "Go 语言", "Go语言", "C 语言", "C语言"]

    private static func pattern(_ words: [String], _ options: NSRegularExpression.Options) -> NSRegularExpression {
        let any = words.sorted { $0.count > $1.count }.map { NSRegularExpression.escapedPattern(for: $0).replacingOccurrences(of: "\\ ", with: " ").replacingOccurrences(of: " ", with: "\\s?") }.joined(separator: "|")
        // 后面允许直接跟版本号（Java17、Vue3），不允许再连字母或 + #；前面不能是字母、数字、点、连字符
        return try! NSRegularExpression(pattern: "(?<![A-Za-z0-9+#._-])(?:\(any))(?![A-Za-z+#_]|[.-][A-Za-z])", options: options)
    }
    private static func latin(_ word: String) -> Bool { word.contains { $0.isASCII && $0.isLetter } }
    nonisolated(unsafe) private static let patterns = [
        pattern(words.filter(latin), [.caseInsensitive]), pattern(exact, []),
        try! NSRegularExpression(pattern: words.filter { !latin($0) }.joined(separator: "|")),
    ]
    /// 网址和邮箱里的词不算技能
    nonisolated(unsafe) private static let address = try! NSRegularExpression(pattern: #"\S*(?:https?:|www\.|@|\.(?:com|cn|io|net|org|dev|me)(?![A-Za-z]))\S*"#, options: [.caseInsensitive])

    /// 一行字里的技能名和它的位置（UTF-16）；分区标题和带起止时间的经历行不取。
    public static func skills(_ line: String) -> [(word: String, range: NSRange)] {
        guard !line.allSatisfy(\.isWhitespace), section(line) == nil, !dated(line) else { return [] }
        let text = line as NSString, whole = NSRange(location: 0, length: text.length)
        let addresses = address.matches(in: line, range: whole).map(\.range)
        return patterns.flatMap { $0.matches(in: line, range: whole) }.map(\.range)
            .filter { one in !addresses.contains { NSIntersectionRange($0, one).length > 0 } }
            .sorted { $0.location < $1.location }.map { (text.substring(with: $0), $0) }
    }
}
