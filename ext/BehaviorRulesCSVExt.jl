module BehaviorRulesCSVExt

using BehaviorRules: BehaviorRules, _CSV_COLUMNS
using CSV: CSV

const _TYPES = [String, String, String, String, Float64, Float64, Float64, Bool]

function BehaviorRules._readCSVRows(path_to_csv::String)
    file = CSV.File(path_to_csv; header=collect(_CSV_COLUMNS), types=_TYPES, comment="//",
                    truestrings=["true", "True", "TRUE", "1"], falsestrings=["false", "False", "FALSE", "0"])
    return [NamedTuple{_CSV_COLUMNS}(map(name -> getproperty(row, name), _CSV_COLUMNS)) for row in file]
end

end
