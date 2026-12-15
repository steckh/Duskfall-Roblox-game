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
			local base = (ctx.runState.DerivedStats.Damage or 10) * 2.5
			for _, enemy in ctx.enemiesNear(ctx.root.Position, 16) do
				ctx.damage(enemy, base, ctx.root.Position)
			end
		end,
	},
	Meteor = {
		Id = "Meteor", Name = "Meteor", Cooldown = 9, ManaCost = 50,
		Description = "Call down a meteor where you aim for massive AoE.",
		Execute = function(ctx)
			local aim = ctx.root.Position + ctx.root.CFrame.LookVector * 20
			ctx.playEffect("Meteor", CFrame.new(aim))
			local base = (ctx.runState.DerivedStats.Damage or 10) * 4
			for _, enemy in ctx.enemiesNear(aim, 14) do
				ctx.damage(enemy, base, aim)
			end
		end,
	},
	Dash = {
		Id = "Dash", Name = "Dash", Cooldown = 4, ManaCost = 20,
		Description = "Blink forward, leaving a damaging trail.",
		Execute = function(ctx)
			local dir = ctx.root.CFrame.LookVector
			local target = ctx.root.Position + dir * 28
			ctx.playEffect("Dash", ctx.root.CFrame)
			ctx.root.CFrame = CFrame.new(target, target + dir)
			local base = (ctx.runState.DerivedStats.Damage or 10) * 1.5
			for _, enemy in ctx.enemiesNear(target, 8) do
				ctx.damage(enemy, base, target)
			end
		end,
	},
}

return Abilities
