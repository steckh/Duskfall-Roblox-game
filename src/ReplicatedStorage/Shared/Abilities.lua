--!strict
-- Abilities
-- Active abilities triggered on a key (default Q). Server-authoritative.
-- Each ability defines a Cooldown and an Execute that the AbilityService runs.
-- Execute receives a context table built by the server; see AbilityService.

export type AbilityContext = {
	player: Player,
	character: Model,
	root: BasePart,
	runState: any,            -- the active RunState
	damage: (target: Model, amount: number, knockFrom: Vector3?) -> (),
	enemiesNear: (pos: Vector3, radius: number) -> { Model },
	playEffect: (name: string, cframe: CFrame, extra: any?) -> (),
}

-- Damage lands in step with the caster's animation (EquipmentController plays
-- it on every client): the spin hits twice, the meteor when it lands.

export type Ability = {
	Id: string,
	Name: string,
	Description: string,
	Cooldown: number,
	Execute: (ctx: AbilityContext) -> (),
}

local Abilities: { [string]: Ability } = {
	Whirlwind = {
		Id = "Whirlwind", Name = "Whirlwind", Cooldown = 6, ManaCost = 30,
		Description = "Spin for heavy damage to all nearby enemies.",
		Execute = function(ctx)
			ctx.playEffect("Whirlwind", ctx.root.CFrame)
			local base = (ctx.runState.DerivedStats.Damage or 10) * 1.3
			local root = ctx.root
			for pulse = 0, 1 do
				task.delay(0.1 + pulse * 0.28, function()
					if not root.Parent then return end
					for _, enemy in ctx.enemiesNear(root.Position, 16) do
						ctx.damage(enemy, base, root.Position)
					end
				end)
			end
		end,
	},
	Meteor = {
		Id = "Meteor", Name = "Meteor", Cooldown = 9, ManaCost = 50,
		Description = "Call down a meteor where you aim for massive AoE.",
		Execute = function(ctx)
			local aim = ctx.root.Position + ctx.root.CFrame.LookVector * 20
			ctx.playEffect("Meteor", CFrame.new(aim), { from = ctx.root.Position })
			local base = (ctx.runState.DerivedStats.Damage or 10) * 4
			-- the caster raises it for 0.3s and it falls for 0.3s
			task.delay(0.6, function()
				for _, enemy in ctx.enemiesNear(aim, 14) do
					ctx.damage(enemy, base, aim)
				end
			end)
		end,
	},
	Dash = {
		Id = "Dash", Name = "Dash", Cooldown = 4, ManaCost = 20,
		Description = "Blink forward, leaving a damaging trail.",
		Execute = function(ctx)
			local dir = ctx.root.CFrame.LookVector
			local from = ctx.root.Position
			local target = from + dir * 28
			ctx.playEffect("Dash", ctx.root.CFrame, { from = from, to = target })
			ctx.root.CFrame = CFrame.new(target, target + dir)
			local base = (ctx.runState.DerivedStats.Damage or 10) * 1.5
			-- everything along the path is cut, not only at the landing spot
			local hit = {}
			for i = 0, 4 do
				local p = from + dir * (28 * i / 4)
				for _, enemy in ctx.enemiesNear(p, 7) do
					if not hit[enemy] then hit[enemy] = true; ctx.damage(enemy, base, p) end
				end
			end
		end,
	},
}

return Abilities
