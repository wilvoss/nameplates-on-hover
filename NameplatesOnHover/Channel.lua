local _, ns = ...

-- Which kind of build this is. In "release", the Testers box on the settings page shows only in an alpha, once
-- /noh tester has turned it on (ns.IsTesterBuild in Core.lua).
ns.CHANNEL = "release"
ns.BUILD = nil
