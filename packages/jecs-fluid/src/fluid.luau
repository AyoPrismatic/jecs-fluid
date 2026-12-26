--!strict
--!optimize 2

local fluid = require(script.Parent.Parent.fluid)

export type Action = fluid.Action
export type UsedAs<T> = fluid.UsedAs<T>
export type Source<T> = fluid.Source<T>
export type PropertiesFor<T> = fluid.PropertiesFor<T>

return fluid
