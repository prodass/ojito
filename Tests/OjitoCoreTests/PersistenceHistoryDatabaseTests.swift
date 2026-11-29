import Foundation
import SQLite3
import Testing
import OjitoCore

@Suite("HistoryStore: archivo")
struct PersistenceHistoryDatabaseTests {
    @Test func creaElEsquemaV2ConDiarioDeleteYPermisosPrivados() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let almacen = HistoryStore(fileURL: archivo.url)
        try #require(await almacen.status == .ready)

        let permisosDirectorio = try archivo.permisos(archivo.directorio)
        let permisosArchivo = try archivo.permisos(archivo.url)
        #expect(permisosDirectorio == 0o700)
        #expect(permisosArchivo == 0o600)
        try archivo.abrir { base in
            let version = try base.filas("PRAGMA user_version")
            let diario = try base.filas("PRAGMA journal_mode")
            let vacuum = try base.filas("PRAGMA auto_vacuum")
            let esquema = try base.filas("""
                SELECT name, sql FROM sqlite_schema WHERE type = 'table' ORDER BY name
                """)
            #expect(version == [["2"]])
            #expect(diario == [["delete"]])
            #expect(vacuum == [["2"]])
            #expect(esquema == [
                    ["cursor", "CREATE TABLE cursor (server TEXT NOT NULL, name TEXT NOT NULL, value TEXT NOT NULL, PRIMARY KEY (server, name)) WITHOUT ROWID"],
                    ["gap", "CREATE TABLE gap (server TEXT NOT NULL, start INTEGER NOT NULL, end INTEGER NOT NULL, reason INTEGER NOT NULL, PRIMARY KEY (server, start)) WITHOUT ROWID"],
                    ["processSample", "CREATE TABLE processSample (server TEXT NOT NULL, bucket INTEGER NOT NULL, rank INTEGER NOT NULL, cpu INTEGER NOT NULL, memory INTEGER NOT NULL, user TEXT NOT NULL, command TEXT NOT NULL, PRIMARY KEY (server, bucket, rank)) WITHOUT ROWID"],
                    ["series", "CREATE TABLE series (id INTEGER PRIMARY KEY, server TEXT NOT NULL, kind TEXT NOT NULL, subject TEXT NOT NULL DEFAULT '', UNIQUE (server, kind, subject))"],
                    ["step", "CREATE TABLE step (series INTEGER NOT NULL, bucket INTEGER NOT NULL, avg INTEGER NOT NULL, peak INTEGER NOT NULL, source INTEGER NOT NULL, PRIMARY KEY (series, bucket)) WITHOUT ROWID"],
                    ["tenMinute", "CREATE TABLE tenMinute (series INTEGER NOT NULL, bucket INTEGER NOT NULL, avg INTEGER NOT NULL, peak INTEGER NOT NULL, source INTEGER NOT NULL, PRIMARY KEY (series, bucket)) WITHOUT ROWID"],
                ])
        }
        let archivos = try FileManager.default.contentsOfDirectory(atPath: archivo.directorio.path)
        #expect(archivos == ["history.sqlite"])
    }

    @Test func unaVersionFuturaDesactivaElAlmacenSinCambiarBytes() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        try archivo.prepararDirectorio()
        try archivo.abrir { base in
            try base.ejecutar("CREATE TABLE future (content TEXT); PRAGMA user_version = 3;")
        }
        let antes = try Data(contentsOf: archivo.url)
        let almacen = HistoryStore(fileURL: archivo.url)
        #expect(await almacen.status == .disabled(.unsupportedVersion(3)))
        let despues = try Data(contentsOf: archivo.url)
        #expect(despues == antes)
    }

    @Test func migraV1SinCambiarLasFilasPrevias() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        try archivo.prepararDirectorio()
        let fecha = Date(timeIntervalSince1970: 1_800_000_000)
        try archivo.abrir { base in
            try base.ejecutar("""
                PRAGMA auto_vacuum = INCREMENTAL;
                CREATE TABLE series (id INTEGER PRIMARY KEY, server TEXT NOT NULL, kind TEXT NOT NULL, subject TEXT NOT NULL DEFAULT '', UNIQUE (server, kind, subject));
                CREATE TABLE step (series INTEGER NOT NULL, bucket INTEGER NOT NULL, avg INTEGER NOT NULL, peak INTEGER NOT NULL, source INTEGER NOT NULL, PRIMARY KEY (series, bucket)) WITHOUT ROWID;
                CREATE TABLE tenMinute (series INTEGER NOT NULL, bucket INTEGER NOT NULL, avg INTEGER NOT NULL, peak INTEGER NOT NULL, source INTEGER NOT NULL, PRIMARY KEY (series, bucket)) WITHOUT ROWID;
                CREATE TABLE gap (server TEXT NOT NULL, start INTEGER NOT NULL, end INTEGER NOT NULL, reason INTEGER NOT NULL, PRIMARY KEY (server, start)) WITHOUT ROWID;
                INSERT INTO series VALUES (1, 'fixture', 'load', '');
                INSERT INTO step VALUES (1, 15000000, 150, 200, 0);
                INSERT INTO tenMinute VALUES (1, 2999999, 250, 300, 0);
                INSERT INTO gap VALUES ('fixture', 1799999760, 1800000000, 1);
                PRAGMA user_version = 1;
                """)
        }
        let tablas = ["series", "step", "tenMinute", "gap"]
        let antes = try archivo.abrir { base in try tablas.map { try base.filas("SELECT * FROM " + $0) } }
        let almacen = HistoryStore(fileURL: archivo.url, now: { fecha })
        try #require(await almacen.status == .ready)
        try archivo.abrir { base throws in
            #expect(try base.filas("PRAGMA user_version") == [["2"]])
            #expect(try tablas.map { try base.filas("SELECT * FROM " + $0) } == antes)
            #expect(try base.filas("SELECT count(*) FROM cursor") == [["0"]])
            #expect(try base.filas("SELECT count(*) FROM processSample") == [["0"]])
        }
    }

    @Test func unArchivoBasuraDesactivaElAlmacenSinCambiarBytes() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        try archivo.prepararDirectorio()
        let antes = Data("Esto no es una base de datos".utf8)
        try antes.write(to: archivo.url)
        let almacen = HistoryStore(fileURL: archivo.url)
        #expect(await almacen.status == .disabled(.invalidDatabase))
        let despues = try Data(contentsOf: archivo.url)
        #expect(despues == antes)
    }

    @Test func unaRutaQueNoSePuedeAbrirNoSeReemplaza() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        try FileManager.default.createDirectory(at: archivo.url, withIntermediateDirectories: true)
        let almacen = HistoryStore(fileURL: archivo.url)
        guard case .disabled = await almacen.status else {
            Issue.record("El almacén no se desactivó")
            return
        }
        var esDirectorio: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: archivo.url.path, isDirectory: &esDirectorio))
        #expect(esDirectorio.boolValue)
    }
}

struct ArchivoDeHistorial {
    let directorio = FileManager.default.temporaryDirectory.appending(path: "ojito-tests-\(UUID())", directoryHint: .isDirectory)
    var url: URL { directorio.appending(path: "history.sqlite") }

    func prepararDirectorio() throws {
        try FileManager.default.createDirectory(at: directorio, withIntermediateDirectories: true)
    }

    func limpiar() {
        try? FileManager.default.removeItem(at: directorio)
    }

    func permisos(_ ruta: URL) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: ruta.path)[.posixPermissions] as? Int
    }

    func abrir<T>(_ usar: (BaseDePrueba) throws -> T) throws -> T {
        var conexion: OpaquePointer?
        defer { sqlite3_close(conexion) }
        try #require(sqlite3_open(url.path, &conexion) == SQLITE_OK)
        return try usar(BaseDePrueba(conexion: #require(conexion)))
    }
}

struct BaseDePrueba {
    let conexion: OpaquePointer

    func ejecutar(_ sql: String) throws {
        let codigo = sqlite3_exec(conexion, sql, nil, nil, nil)
        try #require(codigo == SQLITE_OK, "\(error)")
    }

    func filas(_ sql: String, enteros: [Int64] = [], textos: [String] = []) throws -> [[String]] {
        var preparada: OpaquePointer?
        defer { sqlite3_finalize(preparada) }
        let codigo = sqlite3_prepare_v2(conexion, sql, -1, &preparada, nil)
        try #require(codigo == SQLITE_OK, "\(error)")
        let consulta = try #require(preparada)
        for (indice, valor) in enteros.enumerated() {
            try #require(sqlite3_bind_int64(consulta, Int32(indice + 1), valor) == SQLITE_OK)
        }
        for (indice, valor) in textos.enumerated() {
            let posicion = Int32(enteros.count + indice + 1)
            let transitorio = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            try #require(sqlite3_bind_text(consulta, posicion, valor, -1, transitorio) == SQLITE_OK)
        }
        var resultado: [[String]] = []
        var estado = sqlite3_step(consulta)
        while estado == SQLITE_ROW {
            resultado.append((0..<sqlite3_column_count(consulta)).map { indice in
                sqlite3_column_text(consulta, indice).map { String(cString: $0) } ?? ""
            })
            estado = sqlite3_step(consulta)
        }
        try #require(estado == SQLITE_DONE, "\(error)")
        return resultado
    }

    private var error: String { String(cString: sqlite3_errmsg(conexion)) }
}
