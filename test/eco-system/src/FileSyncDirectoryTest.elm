module FileSyncDirectoryTest exposing (main)

{-| `FileSystem.syncDirectory`, `FileSystem.syncDirectories`, and single-step
`FileSystem.writeFileWith` (`createNew` / `sync`) on POSIX and JS backends.
-}

-- CHECK: sync-dir: ok sub1
-- CHECK: sync-dirs-empty: ok ()
-- CHECK: sync-dirs-multi: ok ()
-- CHECK: sync-dir-file: err NotADirectory @file.txt
-- CHECK: sync-dir-missing: err NoSuchFileOrDirectory @missing
-- CHECK: sync-dirs-bad-middle: err NotADirectory @file.txt
-- CHECK: write-with-create-sync: ok fresh.txt
-- CHECK: write-with-read-back: ok hello-sync
-- CHECK: write-with-exists: err FileExists @fresh.txt
-- CHECK: write-with-overwrite-sync: ok fresh.txt
-- CHECK: write-with-read-updated: ok updated-sync
-- EXIT: 0

import FileSystem as File
import FileTestHelp exposing (attempt, bytes, child, file, fromBytes)
import Path
import System
import Task exposing (Task)


label : String -> Task x String -> Task x String
label name =
    Task.map (\s -> name ++ ": " ++ s)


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

                        regularFile =
                            child dir "file.txt"

                        missingDir =
                            child dir "missing"

                        freshFile =
                            child dir "fresh.txt"

                        setup =
                            File.makeDirectory { recursive = False } sub1
                                |> Task.andThen (\_ -> File.makeDirectory { recursive = False } sub2)
                                |> Task.andThen (\_ -> File.writeFile (bytes "x") regularFile)
                                |> Task.map (\_ -> ())
                    in
                    file setup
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
                                    , attempt Path.filenameWithExtension (file (File.syncDirectory missingDir))
                                        |> label "sync-dir-missing"
                                    , attempt (\() -> "()") (file (File.syncDirectories [ dir, regularFile, sub1 ]))
                                        |> label "sync-dirs-bad-middle"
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
