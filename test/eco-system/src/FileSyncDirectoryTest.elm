module FileSyncDirectoryTest exposing (main)

{-| `FileSystem.syncDirectory`, `FileSystem.syncDirectories`, and single-step
`FileSystem.writeFileWith` (`createNew` / `sync`) on POSIX and JS backends.
-}

-- CHECK: sync-dir: ok sub1
-- CHECK: sync-dirs-empty: ok ()
-- CHECK: sync-dirs-multi: ok ()
-- CHECK: sync-dir-file: err NotADirectory @file.txt
-- CHECK: sync-dir-mode0: err NotADirectory @mode0.txt
-- CHECK: sync-dir-fifo: err NotADirectory @pipe.fifo
-- CHECK: sync-dir-missing: err NoSuchFileOrDirectory @missing
-- CHECK: sync-dirs-bad-middle: err NotADirectory @file.txt
-- CHECK: sync-dirs-empty-cwd: ok ()
-- CHECK: sync-dirs-quote-path: err NotADirectory @foo 'bar
-- CHECK: write-with-create-sync: ok fresh.txt
-- CHECK: write-with-read-back: ok hello-sync
-- CHECK: write-with-exists: err FileExists @fresh.txt
-- CHECK: write-with-overwrite-sync: ok fresh.txt
-- CHECK: write-with-read-updated: ok updated-sync
-- EXIT: 0

import ChildProcess
import FileSystem as File
import FileTestHelp exposing (attempt, bytes, child, file, fromBytes)
import Path
import System
import Task exposing (Task)


label : String -> Task x String -> Task x String
label name =
    Task.map (\s -> name ++ ": " ++ s)


mkfifo : Path.Path -> Task String ()
mkfifo fifoPath =
    let
        opts =
            ChildProcess.defaultRunOptions
    in
    ChildProcess.run "mkfifo" [ Path.toPosixString fifoPath ] { opts | shell = ChildProcess.NoShell }
        |> Task.map (\_ -> ())
        |> Task.mapError (\_ -> "mkfifo failed")


main : Platform.Program System.Environment () ()
main =
    FileTestHelp.program
        (\_ ->
            FileTestHelp.withTempDir
                (\dir ->
                    let
                        sub1 =
                            child dir "sub1"

                        sub2 =
                            child dir "sub2"

                        barDir =
                            child dir "bar"

                        regularFile =
                            child dir "file.txt"

                        mode0File =
                            child dir "mode0.txt"

                        fifoPath =
                            child dir "pipe.fifo"

                        quoteFile =
                            child dir "foo 'bar"

                        missingDir =
                            child dir "missing"

                        freshFile =
                            child dir "fresh.txt"

                        noPerms =
                            { owner = [], group = [], others = [] }

                        rwPerms =
                            { owner = [ File.Read, File.Write ], group = [], others = [] }

                        setup =
                            file (File.makeDirectory { recursive = False } sub1)
                                |> Task.andThen (\_ -> file (File.makeDirectory { recursive = False } sub2))
                                |> Task.andThen (\_ -> file (File.makeDirectory { recursive = False } barDir))
                                |> Task.andThen (\_ -> file (File.writeFile (bytes "x") regularFile))
                                |> Task.andThen (\_ -> file (File.writeFile (bytes "0") mode0File))
                                |> Task.andThen (\_ -> file (File.changeAccess noPerms mode0File))
                                |> Task.andThen (\_ -> file (File.writeFile (bytes "q") quoteFile))
                                |> Task.andThen (\_ -> mkfifo fifoPath)
                    in
                    setup
                        |> Task.andThen
                            (\_ ->
                                Task.sequence
                                    [ attempt Path.filenameWithExtension (file (File.syncDirectory sub1))
                                        |> label "sync-dir"
                                    , attempt (\() -> "()") (file (File.syncDirectories []))
                                        |> label "sync-dirs-empty"
                                    , attempt (\() -> "()") (file (File.syncDirectories [ dir, sub1, sub2 ]))
                                        |> label "sync-dirs-multi"
                                    , attempt Path.filenameWithExtension (file (File.syncDirectory regularFile))
                                        |> label "sync-dir-file"
                                    , attempt Path.filenameWithExtension (file (File.syncDirectory mode0File))
                                        |> Task.andThen
                                            (\line ->
                                                File.changeAccess rwPerms mode0File
                                                    |> Task.onError (\_ -> Task.succeed mode0File)
                                                    |> Task.map (\_ -> line)
                                            )
                                        |> label "sync-dir-mode0"
                                    , attempt Path.filenameWithExtension (file (File.syncDirectory fifoPath))
                                        |> label "sync-dir-fifo"
                                    , attempt Path.filenameWithExtension (file (File.syncDirectory missingDir))
                                        |> label "sync-dir-missing"
                                    , attempt (\() -> "()") (file (File.syncDirectories [ dir, regularFile, sub1 ]))
                                        |> label "sync-dirs-bad-middle"
                                    , attempt (\() -> "()") (file (File.syncDirectories [ dir, Path.empty ]))
                                        |> label "sync-dirs-empty-cwd"
                                    , attempt (\() -> "()") (file (File.syncDirectories [ barDir, quoteFile ]))
                                        |> label "sync-dirs-quote-path"
                                    , attempt Path.filenameWithExtension
                                        (file (File.writeFileWith { createNew = True, sync = True } (bytes "hello-sync") freshFile))
                                        |> label "write-with-create-sync"
                                    , attempt fromBytes (file (File.readFile freshFile))
                                        |> label "write-with-read-back"
                                    , attempt Path.filenameWithExtension
                                        (file (File.writeFileWith { createNew = True, sync = True } (bytes "nope") freshFile))
                                        |> label "write-with-exists"
                                    , attempt Path.filenameWithExtension
                                        (file (File.writeFileWith { createNew = False, sync = True } (bytes "updated-sync") freshFile))
                                        |> label "write-with-overwrite-sync"
                                    , attempt fromBytes (file (File.readFile freshFile))
                                        |> label "write-with-read-updated"
                                    ]
                            )
                )
        )
