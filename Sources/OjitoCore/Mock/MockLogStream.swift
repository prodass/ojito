import Foundation

public struct MockLogStream: LogStreaming {
    private let interval: Duration

    public init(interval: Duration = .seconds(2)) {
        self.interval = interval
    }

    public func follow(_ source: LogSource, on server: ServerConfig) -> AsyncThrowingStream<[String], any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: [String].self)
        let task = Task { [interval] in
            continuation.yield(Self.history(for: source.name))
            var tick = 0
            while !Task.isCancelled {
                do { try await Task.sleep(for: interval) } catch { break }
                tick += 1
                continuation.yield([Self.line(tick)])
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    private static func stamp(_ date: Date = .now) -> String {
        date.formatted(.iso8601.year().month().day().dateSeparator(.dash).time(includingFractionalSeconds: true).timeSeparator(.colon)) + "Z"
    }

    private static func history(for name: String) -> [String] {
        let start = Date.now - 120
        return [
            "\(stamp(start))  INFO 1 --- [\(name)] [           main] c.e.Application                          : Starting Application v2.4.1 using Java 21.0.5",
            "\(stamp(start + 2))  INFO 1 --- [\(name)] [           main] com.zaxxer.hikari.HikariDataSource       : HikariPool-1 - Start completed.",
            "\(stamp(start + 3))  WARN 1 --- [\(name)] [           main] o.s.b.a.o.j.JpaBaseConfiguration         : spring.jpa.open-in-view is enabled by default",
            "\(stamp(start + 40)) ERROR 1 --- [\(name)] [nio-8080-exec-3] o.a.c.c.C.[.[.[/].[dispatcherServlet]    : Request processing failed: java.lang.IllegalStateException: Pedido sin cliente",
            "java.lang.IllegalStateException: Pedido sin cliente",
            "\tat com.example.orders.OrderService.place(OrderService.java:57)",
            "\tat com.example.orders.OrderController.create(OrderController.java:31)",
            "\t... 48 common frames omitted",
            "Picked up JAVA_TOOL_OPTIONS: -XX:MaxRAMPercentage=75",
        ]
    }

    private static func line(_ tick: Int) -> String {
        let level = tick % 7 == 0 ? "WARN" : " INFO"
        return "\(stamp()) \(level) 1 --- [app] [nio-8080-exec-\(tick % 8 + 1)] c.e.RequestLoggingFilter : GET /api/orders status=200 \(20 + tick % 30)ms"
    }
}
