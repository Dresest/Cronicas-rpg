-- Crónicas RPG. Cambio aplicado a Supabase en producción el 2026-12-06.
-- Hasta 20 solicitudes pendientes de habilidad personal POR PERSONAJE.
-- Respeta propietarios, validaciones de habilidad, exclusión de nombres duplicados,
-- RLS de la tabla y los permisos de ejecución existentes.
-- Copia fiel de la función verificada en Supabase después del cambio.

CREATE OR REPLACE FUNCTION public.propose_personal_skill(p_character_id uuid, p_name text, p_description text, p_kind text, p_purchase_pc integer, p_upgrade_pc integer, p_max_rank integer, p_min_level integer, p_resource_name text, p_resource_cost integer)
 RETURNS personal_skill_proposals
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_proposal public.personal_skill_proposals;
DECLARE v_resource text;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(
   SELECT 1 FROM public.characters c JOIN public.profiles p ON p.id=c.owner_id
   WHERE c.id=p_character_id AND c.owner_id=auth.uid() AND p.role='jugador'
 ) THEN RAISE EXCEPTION 'Solo puedes proponer habilidades para tu propio personaje de jugador';END IF;
 IF p_name IS NULL OR char_length(btrim(p_name)) NOT BETWEEN 2 AND 70
   OR p_description IS NULL OR char_length(btrim(p_description)) NOT BETWEEN 1 AND 1500
   OR p_kind IS NULL OR p_kind NOT IN ('activa','pasiva')
   OR p_purchase_pc IS NULL OR p_purchase_pc NOT BETWEEN 0 AND 100000
   OR p_upgrade_pc IS NULL OR p_upgrade_pc NOT BETWEEN 1 AND 100000
   OR p_max_rank IS NULL OR p_max_rank NOT BETWEEN 1 AND 20
   OR p_min_level IS NULL OR p_min_level NOT BETWEEN 1 AND 10000
   OR p_resource_cost IS NULL OR p_resource_cost NOT BETWEEN 0 AND 1000000
 THEN RAISE EXCEPTION 'Revisa los datos de la habilidad';END IF;
 v_resource:=nullif(btrim(p_resource_name),'');
 IF (p_kind='pasiva' AND (v_resource IS NOT NULL OR p_resource_cost<>0))
 OR (p_kind='activa' AND ((v_resource IS NULL AND p_resource_cost<>0)
                         OR (v_resource IS NOT NULL AND p_resource_cost=0)))
 OR (v_resource IS NOT NULL AND char_length(v_resource)>40)
 THEN RAISE EXCEPTION 'El recurso y su coste no coinciden con el tipo de habilidad';END IF;
 -- Límite y exclusión por nombre en el mismo personaje, evitando envíos repetidos.
 PERFORM 1 FROM public.characters WHERE id=p_character_id FOR UPDATE;
 IF (SELECT count(*) FROM public.personal_skill_proposals
     WHERE character_id=p_character_id AND status='pendiente')>=20
 THEN RAISE EXCEPTION 'Tienes veinte propuestas pendientes. Espera la revisión del DM';END IF;
 IF EXISTS (SELECT 1 FROM public.personal_skill_proposals
            WHERE character_id=p_character_id AND status='pendiente'
              AND lower(btrim(name))=lower(btrim(p_name)))
 THEN RAISE EXCEPTION 'Ya solicitaste una habilidad con este nombre';END IF;
 INSERT INTO public.personal_skill_proposals
  (character_id,name,description,kind,purchase_pc,upgrade_pc,max_rank,min_level,resource_name,resource_cost)
 VALUES(p_character_id,btrim(p_name),btrim(p_description),p_kind,
        0,10,3,1,v_resource,p_resource_cost)
 RETURNING * INTO v_proposal;
 PERFORM private.log_action(p_character_id,'personal_skill_proposed',
  jsonb_build_object('proposal_id',v_proposal.id,'name',v_proposal.name,
   'kind',v_proposal.kind,'resource',v_resource,'cost',p_resource_cost));
 RETURN v_proposal;
END;$function$

