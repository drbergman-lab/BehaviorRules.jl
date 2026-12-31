using BehaviorRules
using Documenter

DocMeta.setdocmeta!(BehaviorRules, :DocTestSetup, :(using BehaviorRules); recursive=true)

makedocs(;
    modules=[BehaviorRules],
    authors="Daniel Bergman <danielrbergman@gmail.com> and contributors",
    sitename="BehaviorRules.jl",
    repo=Remotes.GitHub("drbergman-lab", "BehaviorRules.jl"),
    format=Documenter.HTML(;
        canonical="https://drbergman-lab.github.io/BehaviorRules.jl",
        edit_link="main",
        assets=String[]
    ),
    pages=[
        "Home" => "index.md",
        "The rules" => "rules.md",
        "The file format" => "format.md",
        "The CSV format" => "csv.md",
        "Documentation" => [
            "lib/names.md",
            "lib/validate.md",
            "lib/formulas.md",
            "lib/tree.md",
            "lib/simulator.md",
            "lib/files.md",
            "lib/explore.md",
        ],
    ]
)

deploydocs(;
    repo="github.com/drbergman-lab/BehaviorRules.jl",
    devbranch="main",
    push_preview=true,
)
